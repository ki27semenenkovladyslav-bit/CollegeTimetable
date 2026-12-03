// Візуалізація плану EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) і порівняння варіантів «до» / «після».
// Увесь текст плану виводиться через textContent (без innerHTML), тож дані плану не можуть
// вставити розмітку в сторінку.
(function () {
    "use strict";

    var controls = document.getElementById("plan-controls");
    if (!controls) {
        return;
    }
    var planUrl = controls.getAttribute("data-plan-url");
    var runId = controls.getAttribute("data-run");
    var querySelect = document.getElementById("plan-query");
    var selectA = document.getElementById("plan-a");
    var selectB = document.getElementById("plan-b");
    var viewA = document.getElementById("plan-a-view");
    var viewB = document.getElementById("plan-b-view");
    var cache = {};

    // Поля вузла, які варто показати як деталі (у порядку важливості)
    var DETAIL_KEYS = [
        "Index Cond", "Recheck Cond", "Hash Cond", "Merge Cond", "Join Filter", "Filter",
        "Rows Removed by Filter", "Rows Removed by Join Filter", "Rows Removed by Index Recheck",
        "Heap Fetches", "Index Searches", "Exact Heap Blocks", "Lossy Heap Blocks",
        "Sort Key", "Presorted Key", "Sort Method", "Sort Space Used", "Sort Space Type",
        "Group Key", "Hash Buckets", "Hash Batches", "Peak Memory Usage",
        "Cache Key", "Cache Hits", "Cache Misses", "Cache Evictions",
        "Workers Planned", "Workers Launched", "Subplan Name"
    ];

    function el(tag, className, text) {
        var node = document.createElement(tag);
        if (className) {
            node.className = className;
        }
        if (text !== undefined && text !== null) {
            node.textContent = String(text);
        }
        return node;
    }

    function fmtMs(value) {
        if (value === undefined || value === null || isNaN(value)) {
            return "—";
        }
        return value >= 100 ? Math.round(value).toLocaleString("uk-UA") + " мс"
                            : value.toLocaleString("uk-UA", { maximumFractionDigits: 2 }) + " мс";
    }

    function fmtNum(value) {
        return value === undefined || value === null ? "—" : Math.round(value).toLocaleString("uk-UA");
    }

    // Повний («включний») час вузла: час одного виконання × кількість виконань
    function inclusive(node) {
        return (node["Actual Total Time"] || 0) * (node["Actual Loops"] || 1);
    }

    function describe(node) {
        var parts = [];
        if (node["Relation Name"]) {
            parts.push("on " + node["Relation Name"] + (node["Alias"] && node["Alias"] !== node["Relation Name"] ? " " + node["Alias"] : ""));
        }
        if (node["Index Name"]) {
            parts.push("using " + node["Index Name"]);
        }
        if (node["CTE Name"]) {
            parts.push("CTE " + node["CTE Name"]);
        }
        return parts.join(" ");
    }

    function renderNode(node, totalMs) {
        var li = el("li");
        var box = el("div", "node");
        var children = node["Plans"] || [];
        var own = Math.max(0, inclusive(node) - children.reduce(function (sum, c) { return sum + inclusive(c); }, 0));
        var share = totalMs > 0 ? Math.min(1, own / totalMs) : 0;
        if (share >= 0.25) {
            box.classList.add("hot");
        }

        var head = el("div", "head");
        var title = node["Node Type"];
        if (node["Strategy"] && node["Strategy"] !== "Plain") {
            title = node["Strategy"] + " " + title;
        }
        if (node["Parallel Aware"]) {
            title = "Parallel " + title;
        }
        if (node["Parent Relationship"] === "SubPlan" || node["Parent Relationship"] === "InitPlan") {
            head.appendChild(el("span", "badge", node["Subplan Name"] || node["Parent Relationship"]));
        }
        head.appendChild(el("span", "type", title));
        var rel = describe(node);
        if (rel) {
            head.appendChild(el("span", "rel", rel));
        }
        box.appendChild(head);

        // Час, рядки (оцінка проти факту), цикли, буфери
        var stats = el("div", "stats");
        stats.appendChild(document.createTextNode(fmtMs(inclusive(node)) + " · власний ≈ " + fmtMs(own) +
            " (" + Math.round(share * 100) + "%) · рядків "));
        var actual = node["Actual Rows"];
        var planned = node["Plan Rows"];
        var rows = el("span", null, fmtNum(actual) + " (оцінка " + fmtNum(planned) + ")");
        if (actual !== undefined && planned !== undefined) {
            var ratio = Math.max(actual, 1) / Math.max(planned, 1);
            if (ratio >= 10 || ratio <= 0.1) {
                rows.className = "misestimate";
                rows.title = "Оцінка планувальника відрізняється від факту в " +
                    (ratio >= 1 ? Math.round(ratio) : Math.round(1 / ratio)) + " разів";
            }
        }
        stats.appendChild(rows);
        var extra = [];
        if ((node["Actual Loops"] || 1) > 1) {
            extra.push("loops " + fmtNum(node["Actual Loops"]));
        }
        if (node["Shared Hit Blocks"] || node["Shared Read Blocks"]) {
            extra.push("буфери hit " + fmtNum(node["Shared Hit Blocks"]) + " / read " + fmtNum(node["Shared Read Blocks"]));
        }
        if (node["Temp Written Blocks"]) {
            extra.push("temp written " + fmtNum(node["Temp Written Blocks"]));
        }
        if (extra.length) {
            stats.appendChild(document.createTextNode(" · " + extra.join(" · ")));
        }
        box.appendChild(stats);

        var bar = el("div", "share");
        var fill = el("span");
        fill.style.width = (share * 100).toFixed(1) + "%";
        bar.appendChild(fill);
        box.appendChild(bar);

        DETAIL_KEYS.forEach(function (key) {
            var value = node[key];
            if (value === undefined || value === null || value === "" || key === "Subplan Name") {
                return;
            }
            // Нульові лічильники — шум; але «Heap Fetches: 0» якраз важливий (Index Only Scan без звернень до таблиці)
            if (value === 0 && key !== "Heap Fetches") {
                return;
            }
            if (Array.isArray(value)) {
                value = value.join(", ");
            }
            box.appendChild(el("div", "detail", key + ": " + value));
        });

        li.appendChild(box);
        if (children.length) {
            var ul = el("ul");
            children.forEach(function (child) {
                ul.appendChild(renderNode(child, totalMs));
            });
            li.appendChild(ul);
        }
        return li;
    }

    // Назва вузла: стратегія, Parallel, сам вузол (для дерева й полум'яного графіка)
    function nodeTitle(node) {
        var title = node["Node Type"];
        if (node["Strategy"] && node["Strategy"] !== "Plain") {
            title = node["Strategy"] + " " + title;
        }
        if (node["Parallel Aware"]) {
            title = "Parallel " + title;
        }
        return title;
    }

    // Полум'яний графік (icicle): ширина — частка повного часу вузла від батьківського,
    // колір — частка власного часу від усього запиту. Діти не можуть зайняти більше 100 % батька
    // (у паралельних планах сума часу воркерів буває більшою за час Gather — нормуємо).
    function flameNode(node, totalMs, depth) {
        var ms = inclusive(node);
        var children = node["Plans"] || [];
        var childSum = children.reduce(function (sum, c) { return sum + inclusive(c); }, 0);
        var own = Math.max(0, ms - childSum);
        var heat = totalMs > 0 ? Math.min(1, (own / totalMs) * 2.2) : 0;
        var wrap = el("div", "fl-node");
        var bar = el("div", "fl-bar");
        bar.style.setProperty("--heat", heat.toFixed(3));
        bar.style.setProperty("--depth", depth);
        var rel = describe(node);
        bar.title = nodeTitle(node) + (rel ? " " + rel : "") + "\n" + fmtMs(ms) + ", власний ≈ " + fmtMs(own) +
            "\nрядків " + fmtNum(node["Actual Rows"]) + " (оцінка " + fmtNum(node["Plan Rows"]) + ")" +
            ((node["Actual Loops"] || 1) > 1 ? ", loops " + fmtNum(node["Actual Loops"]) : "");
        bar.appendChild(el("span", "fl-name", nodeTitle(node)));
        bar.appendChild(el("span", "fl-ms", fmtMs(ms)));
        wrap.appendChild(bar);
        if (children.length) {
            var row = el("div", "fl-children");
            var base = Math.max(ms, childSum) || 1;
            children.forEach(function (child) {
                var n = flameNode(child, totalMs, depth + 1);
                n.style.width = (inclusive(child) / base * 100).toFixed(2) + "%";
                row.appendChild(n);
            });
            wrap.appendChild(row);
        }
        return wrap;
    }

    var viewMode = "tree";

    function renderPlan(target, data) {
        target.textContent = "";
        var explain = data.plan[0];
        var totalMs = explain["Execution Time"] || 0;
        var rootNode = explain["Plan"];

        var head = el("div", "plan-head");
        head.appendChild(el("strong", null, fmtMs(totalMs)));
        head.appendChild(el("span", null, "планування " + fmtMs(explain["Planning Time"]) +
            " · буфери hit " + fmtNum(rootNode["Shared Hit Blocks"]) + " / read " + fmtNum(rootNode["Shared Read Blocks"])));
        target.appendChild(head);

        if (viewMode === "flame") {
            var flame = el("div", "flame");
            flame.appendChild(flameNode(rootNode, totalMs, 0));
            target.appendChild(flame);
        } else {
            var tree = el("div", "plan");
            var ul = el("ul");
            ul.appendChild(renderNode(rootNode, totalMs));
            tree.appendChild(ul);
            target.appendChild(tree);
        }

        if (data.sql) {
            var details = el("details", "sql");
            details.appendChild(el("summary", null, "Текст SQL варіанта"));
            details.appendChild(el("pre", null, data.sql));
            target.appendChild(details);
        }
    }

    function load(variant, target) {
        var query = querySelect.value;
        var key = runId + "/" + query + "/" + variant;
        target.textContent = "Завантаження плану…";
        var done = function (data) { renderPlan(target, data); };
        if (cache[key]) {
            done(cache[key]);
            return;
        }
        var params = new URLSearchParams({ run: runId, query: query, variant: variant });
        fetch(planUrl + "?" + params.toString(), { headers: { "Accept": "application/json" } })
            .then(function (r) {
                if (!r.ok) {
                    throw new Error("HTTP " + r.status);
                }
                return r.json();
            })
            .then(function (data) {
                cache[key] = data;
                done(data);
            })
            .catch(function (e) {
                target.textContent = "Не вдалося завантажити план: " + e.message;
            });
    }

    function fillVariants() {
        var option = querySelect.options[querySelect.selectedIndex];
        var variants = (option.getAttribute("data-variants") || "").split(",").filter(Boolean);
        [selectA, selectB].forEach(function (select) {
            select.textContent = "";
            variants.forEach(function (v) {
                select.appendChild(el("option", null, v)).value = v;
            });
        });
        selectA.selectedIndex = 0;
        selectB.selectedIndex = variants.length - 1;
        load(selectA.value, viewA);
        load(selectB.value, viewB);
    }

    document.querySelectorAll("input[name='plan-view']").forEach(function (radio) {
        radio.addEventListener("change", function () {
            viewMode = radio.value;
            var hint = document.getElementById("flame-hint");
            if (hint) {
                hint.hidden = viewMode !== "flame";
            }
            load(selectA.value, viewA);
            load(selectB.value, viewB);
        });
    });
    querySelect.addEventListener("change", fillVariants);
    selectA.addEventListener("change", function () { load(selectA.value, viewA); });
    selectB.addEventListener("change", function () { load(selectB.value, viewB); });
    fillVariants();
})();
