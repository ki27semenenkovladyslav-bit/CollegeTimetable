// CollegeTimetable — оболонка інтерфейсу: тема, бічне меню, палітра команд (Ctrl+K), тости,
// «дзвінок» (поточна пара за київським часом), клавіші ← → для тижнів, друк.
// Сторінки працюють і без JavaScript; текст із даних виводиться лише через textContent.
(function () {
    "use strict";

    var root = document.documentElement;
    var reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
    var systemDark = window.matchMedia("(prefers-color-scheme: dark)");

    function store(key, value) {
        try { localStorage.setItem(key, value); } catch (e) { /* приватний режим — без збереження */ }
    }

    function read(key) {
        try { return localStorage.getItem(key); } catch (e) { return null; }
    }

    function svgIcon(href) {
        var svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
        svg.setAttribute("class", "icon");
        svg.setAttribute("aria-hidden", "true");
        var use = document.createElementNS("http://www.w3.org/2000/svg", "use");
        use.setAttribute("href", href);
        svg.appendChild(use);
        return svg;
    }

    function isTyping(target) {
        return target instanceof HTMLElement
            && (target.isContentEditable || /^(INPUT|SELECT|TEXTAREA)$/.test(target.tagName) || !!target.closest(".combo"));
    }

    // ------------------------------------------------------------- тема: світла / темна / як у системі
    function applyTheme(choice) {
        var dark = choice === "dark" || (choice === "system" && systemDark.matches);
        root.setAttribute("data-theme", dark ? "dark" : "light");
        root.setAttribute("data-theme-choice", choice);
        var meta = document.querySelector("meta[name='theme-color']");
        if (meta) {
            meta.setAttribute("content", dark ? "#080b17" : "#eceff3");
        }
    }

    // Нова тема «розходиться» колом від точки origin (кнопки) — View Transitions API + clip-path
    function setTheme(choice, origin) {
        store("tt-theme", choice);
        if (!document.startViewTransition || reducedMotion.matches || document.visibilityState !== "visible") {
            applyTheme(choice);
            return;
        }
        var x = origin ? origin.x : window.innerWidth - 40;
        var y = origin ? origin.y : 32;
        var radius = Math.hypot(Math.max(x, window.innerWidth - x), Math.max(y, window.innerHeight - y));
        root.classList.add("theme-anim");
        var transition = document.startViewTransition(function () { applyTheme(choice); });
        transition.ready.then(function () {
            root.animate(
                { clipPath: ["circle(0px at " + x + "px " + y + "px)", "circle(" + radius + "px at " + x + "px " + y + "px)"] },
                { duration: 700, easing: "cubic-bezier(.4,0,.2,1)", pseudoElement: "::view-transition-new(root)" });
        }).catch(function () { /* перехід пропущено — тему все одно застосовано */ });
        transition.finished.then(function () { root.classList.remove("theme-anim"); },
                                 function () { root.classList.remove("theme-anim"); });
    }

    document.querySelectorAll("[data-theme-toggle]").forEach(function (button) {
        button.addEventListener("click", function () {
            var r = button.getBoundingClientRect();
            setTheme(root.getAttribute("data-theme") === "dark" ? "light" : "dark",
                     { x: r.left + r.width / 2, y: r.top + r.height / 2 });
        });
    });
    systemDark.addEventListener("change", function () {
        if ((read("tt-theme") || "system") === "system") {
            applyTheme("system");
        }
    });

    // ------------------------------------------------------------- бічне меню: згортання й висувна панель
    var sidebar = document.getElementById("sidebar");
    var collapseButton = document.querySelector("[data-sidebar-toggle]");

    function syncCollapseTitle() {
        if (collapseButton) {
            collapseButton.title = root.getAttribute("data-sidebar") === "collapsed" ? "Розгорнути меню" : "Згорнути меню";
        }
    }

    function toggleCollapse() {
        var collapsed = root.getAttribute("data-sidebar") === "collapsed";
        if (collapsed) {
            root.removeAttribute("data-sidebar");
        } else {
            root.setAttribute("data-sidebar", "collapsed");
        }
        store("tt-sidebar", collapsed ? "expanded" : "collapsed");
        syncCollapseTitle();
    }

    function openDrawer() {
        root.setAttribute("data-drawer", "open");
        var active = sidebar && (sidebar.querySelector(".side-nav a.active") || sidebar.querySelector(".side-nav a"));
        if (active) {
            active.focus();
        }
    }

    function closeDrawer() {
        if (root.getAttribute("data-drawer") === "open") {
            root.removeAttribute("data-drawer");
            var opener = document.querySelector("[data-sidebar-open]");
            if (opener) {
                opener.focus();
            }
        }
    }

    if (collapseButton) {
        collapseButton.addEventListener("click", toggleCollapse);
        syncCollapseTitle();
    }
    document.querySelectorAll("[data-sidebar-open]").forEach(function (b) { b.addEventListener("click", openDrawer); });
    document.querySelectorAll("[data-sidebar-close]").forEach(function (b) { b.addEventListener("click", closeDrawer); });
    window.matchMedia("(min-width: 1001px)").addEventListener("change", function (e) {
        if (e.matches) {
            root.removeAttribute("data-drawer");
        }
    });

    // ------------------------------------------------------------- списки з пошуком (понад 12 варіантів або data-search)
    // Власний список поверх звичайного <select>: сам select лишається у формі (значення, onchange, валідація),
    // тож сервер і обробники нічого не помічають. Пошук — за підрядками без урахування регістру й апострофа.
    function comboNormalize(text) {
        return (text || "").toLowerCase().replace(/[’ʼ`']/g, "").replace(/\s+/g, " ").trim();
    }

    function enhanceSelect(select) {
        if (select.multiple || select.closest(".palette") || select.hasAttribute("data-no-search") || select.dataset.combo) {
            return;
        }
        select.dataset.combo = "1";
        var wrap = document.createElement("div");
        wrap.className = "combo";
        select.parentNode.insertBefore(wrap, select);
        wrap.appendChild(select);
        select.classList.add("combo-native");
        select.tabIndex = -1;
        select.setAttribute("aria-hidden", "true");

        var button = document.createElement("button");
        button.type = "button";
        button.className = "combo-button";
        button.setAttribute("aria-haspopup", "listbox");
        button.setAttribute("aria-expanded", "false");
        if (select.id) {
            var label = document.querySelector("label[for='" + select.id + "']");
            if (label) {
                label.setAttribute("for", select.id + "-combo");
                button.id = select.id + "-combo";
            }
        }
        var text = document.createElement("span");
        text.className = "combo-text";
        button.appendChild(text);
        button.appendChild(svgIcon("#i-chevron-down"));
        wrap.appendChild(button);

        var panel = document.createElement("div");
        panel.className = "combo-panel";
        panel.hidden = true;
        var search = document.createElement("input");
        search.type = "search";
        search.className = "combo-search";
        search.placeholder = "Пошук…";
        search.setAttribute("autocomplete", "off");
        search.setAttribute("aria-label", "Пошук у списку");
        var list = document.createElement("ul");
        list.className = "combo-list";
        list.setAttribute("role", "listbox");
        panel.appendChild(search);
        panel.appendChild(list);
        wrap.appendChild(panel);

        var shown = [];
        var active = 0;

        function syncLabel() {
            var option = select.options[select.selectedIndex];
            text.textContent = option ? option.text : "";
            button.disabled = select.disabled;
        }

        function render() {
            var tokens = comboNormalize(search.value).split(" ").filter(Boolean);
            list.textContent = "";
            shown = [];
            Array.prototype.forEach.call(select.options, function (option, index) {
                var hay = comboNormalize(option.text);
                if (option.disabled || !tokens.every(function (t) { return hay.indexOf(t) >= 0; })) {
                    return;
                }
                var li = document.createElement("li");
                li.className = "combo-option";
                li.setAttribute("role", "option");
                li.textContent = option.text;
                li.setAttribute("aria-selected", index === select.selectedIndex ? "true" : "false");
                li.addEventListener("mousedown", function (e) { e.preventDefault(); choose(index); });
                list.appendChild(li);
                shown.push({ li: li, index: index });
            });
            if (shown.length === 0) {
                var empty = document.createElement("li");
                empty.className = "combo-empty";
                empty.textContent = "Нічого не знайдено";
                list.appendChild(empty);
            }
            var current = shown.findIndex(function (x) { return x.index === select.selectedIndex; });
            active = search.value ? 0 : Math.max(0, current);
            highlight();
        }

        function highlight() {
            shown.forEach(function (x, i) { x.li.classList.toggle("is-active", i === active); });
            if (shown[active]) {
                shown[active].li.scrollIntoView({ block: "nearest" });
            }
        }

        function open() {
            if (select.disabled) {
                return;
            }
            panel.hidden = false;
            wrap.classList.add("is-open");
            button.setAttribute("aria-expanded", "true");
            search.value = "";
            render();
            search.focus();
        }

        function close(focusButton) {
            panel.hidden = true;
            wrap.classList.remove("is-open");
            button.setAttribute("aria-expanded", "false");
            if (focusButton) {
                button.focus();
            }
        }

        function choose(index) {
            close(true);
            if (select.selectedIndex !== index) {
                select.selectedIndex = index;
                syncLabel();
                select.dispatchEvent(new Event("change", { bubbles: true }));
            }
        }

        button.addEventListener("click", function () { if (panel.hidden) { open(); } else { close(false); } });
        button.addEventListener("keydown", function (e) {
            if (e.key === "ArrowDown" || e.key === "ArrowUp" || (e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey)) {
                e.preventDefault();
                open();
                if (e.key.length === 1) {
                    search.value = e.key;
                    render();
                }
            }
        });
        search.addEventListener("input", render);
        search.addEventListener("keydown", function (e) {
            if (e.key === "ArrowDown") {
                e.preventDefault();
                active = Math.min(active + 1, shown.length - 1);
                highlight();
            } else if (e.key === "ArrowUp") {
                e.preventDefault();
                active = Math.max(active - 1, 0);
                highlight();
            } else if (e.key === "Enter") {
                e.preventDefault();
                if (shown[active]) {
                    choose(shown[active].index);
                }
            } else if (e.key === "Escape") {
                e.preventDefault();
                e.stopPropagation();
                close(true);
            } else if (e.key === "Tab") {
                close(false);
            }
        });
        document.addEventListener("mousedown", function (e) {
            if (!panel.hidden && !wrap.contains(e.target)) {
                close(false);
            }
        });
        select.addEventListener("change", syncLabel);
        new MutationObserver(syncLabel).observe(select, { childList: true, subtree: true, attributes: true });
        syncLabel();
    }

    document.querySelectorAll("main select").forEach(function (select) {
        if (select.hasAttribute("data-search") || select.options.length > 12) {
            enhanceSelect(select);
        }
    });

    // ------------------------------------------------------------- адаптивні таблиці: підписи для карток на телефоні
    function labelTable(table) {
        var head = table.tHead && table.tHead.rows[0];
        if (!head) {
            return;
        }
        var labels = Array.prototype.map.call(head.cells, function (th) { return th.textContent.replace(/\s+/g, " ").trim(); });
        Array.prototype.forEach.call(table.tBodies, function (body) {
            Array.prototype.forEach.call(body.rows, function (tr) {
                var col = 0;
                Array.prototype.forEach.call(tr.cells, function (td) {
                    if (!td.hasAttribute("data-label")) {
                        td.setAttribute("data-label", labels[col] || "");
                    }
                    col += td.colSpan || 1;
                });
            });
        });
        table.classList.add("table-cards");
    }
    window.ttLabelTable = labelTable;
    document.querySelectorAll("main table:not(.grid)").forEach(labelTable);

    // ------------------------------------------------------------- сітка розкладу на телефоні: список днів
    // Будується з тієї самої таблиці (заняття — копії блоків, разом із формами дій); на ширших екранах прихований.
    document.querySelectorAll("main table.grid").forEach(function (grid) {
        var wrap = grid.closest(".table-wrap");
        var headCells = grid.tHead ? Array.prototype.slice.call(grid.tHead.rows[0].cells, 1) : [];
        if (!wrap || headCells.length === 0) {
            return;
        }
        var agenda = document.createElement("div");
        agenda.className = "agenda";
        agenda.setAttribute("data-stagger", "");
        headCells.forEach(function (th, i) {
            var day = document.createElement("section");
            day.className = "agenda-day" + (th.classList.contains("today") ? " today" : "");
            var head = document.createElement("h3");
            head.className = "agenda-head";
            var name = document.createElement("span");
            name.textContent = th.childNodes[0] ? th.childNodes[0].textContent.trim() : th.textContent.trim();
            head.appendChild(name);
            var date = th.querySelector(".muted");
            if (date) {
                var d = document.createElement("span");
                d.className = "muted";
                d.textContent = date.textContent;
                head.appendChild(d);
            }
            day.appendChild(head);
            var any = false;
            Array.prototype.forEach.call(grid.tBodies[0].rows, function (tr) {
                var cell = tr.cells[i + 1];
                var lessons = cell ? cell.querySelectorAll(".lesson") : [];
                if (!lessons.length) {
                    return;
                }
                any = true;
                var row = document.createElement("div");
                row.className = "agenda-row";
                row.setAttribute("data-pair", tr.getAttribute("data-pair") || "");
                var pair = document.createElement("div");
                pair.className = "agenda-pair";
                var no = document.createElement("strong");
                var pairCell = tr.cells[0];
                no.textContent = pairCell.querySelector("strong") ? pairCell.querySelector("strong").textContent : "";
                var time = document.createElement("span");
                time.textContent = pairCell.textContent.replace(no.textContent, "").trim();
                pair.appendChild(no);
                pair.appendChild(time);
                var box = document.createElement("div");
                box.className = "agenda-lessons";
                lessons.forEach(function (lesson) { box.appendChild(lesson.cloneNode(true)); });
                row.appendChild(pair);
                row.appendChild(box);
                day.appendChild(row);
            });
            if (!any) {
                var empty = document.createElement("p");
                empty.className = "agenda-empty";
                empty.textContent = "Пар немає";
                day.appendChild(empty);
            }
            agenda.appendChild(day);
        });
        wrap.insertAdjacentElement("afterend", agenda);
    });

    // Підрозділи меню: розгорнути / згорнути (анімація висоти — у CSS)
    document.querySelectorAll("[data-nav-toggle]").forEach(function (toggle) {
        toggle.addEventListener("click", function () {
            var item = toggle.closest(".nav-item");
            var open = !item.classList.contains("is-open");
            item.classList.toggle("is-open", open);
            toggle.setAttribute("aria-expanded", open ? "true" : "false");
        });
    });
    // Підрозділ-якір на тій самій сторінці: закрити висувну панель після переходу
    document.querySelectorAll(".nav-sub a[data-anchor]").forEach(function (a) {
        a.addEventListener("click", closeDrawer);
    });

    // Нещодавні сторінки (лише цей браузер): заголовок сторінки + обраний об'єкт фільтра
    (function recentPages() {
        var box = document.querySelector("[data-recent]");
        var list = document.querySelector("[data-recent-list]");
        var h1 = document.querySelector("main h1");
        var account = sidebar && sidebar.getAttribute("data-account");
        if (!box || !list || !h1 || !account) {
            return;
        }
        // Окремий список для кожного облікового запису: в іншої ролі ті самі сторінки можуть бути недоступні
        var key = "tt-recent:" + account;
        try { localStorage.removeItem("tt-recent"); } catch (e) { /* старий спільний список — більше не використовується */ }
        var here = location.pathname + location.search;
        var pick = document.querySelector("main .toolbar select#id, main .toolbar select#group");
        var detail = pick && pick.selectedIndex >= 0 ? pick.options[pick.selectedIndex].text : "";
        var activeLink = document.querySelector(".side-nav .nav-link.active use");
        var inMenu = !!activeLink;
        var entry = {
            url: here, label: (document.title.split(" | ")[0] || h1.textContent).replace(/\s+/g, " ").trim(), detail: detail,
            icon: activeLink ? activeLink.getAttribute("href") : "#i-history"
        };
        var saved = [];
        try { saved = JSON.parse(read(key) || "[]"); } catch (e) { saved = []; }
        saved = saved.filter(function (x) { return x && x.url !== here && x.url; });
        var show = saved.slice(0, 4);
        // Сторінки поза меню («Немає доступу», помилка) не запам'ятовуються
        if (inMenu) {
            saved.unshift(entry);
        }
        store(key, JSON.stringify(saved.slice(0, 8)));
        if (show.length === 0) {
            return;
        }
        show.forEach(function (x) {
            var a = document.createElement("a");
            a.href = x.url;
            a.title = x.label + (x.detail ? ", " + x.detail : "");
            a.appendChild(svgIcon(/^#i-[a-z-]+$/.test(x.icon) ? x.icon : "#i-history"));
            var text = document.createElement("span");
            var b = document.createElement("b");
            b.textContent = x.label;
            text.appendChild(b);
            if (x.detail) {
                var small = document.createElement("small");
                small.textContent = x.detail;
                text.appendChild(small);
            }
            a.appendChild(text);
            list.appendChild(a);
        });
        box.hidden = false;
    })();

    // ------------------------------------------------------------- картка заняття (натискання або Enter на блоці)
    var card = null;
    var cardFor = null;

    function closeCard() {
        if (card) {
            var old = card;
            old.classList.add("is-leaving");
            window.setTimeout(function () { old.remove(); }, 220);
            card = null;
            if (cardFor) {
                cardFor.classList.remove("is-carded");
            }
            cardFor = null;
        }
    }

    function personRow(label, name, id) {
        var row = document.createElement("div");
        row.className = "lc-row";
        var dt = document.createElement("span");
        dt.className = "lc-label";
        dt.textContent = label;
        row.appendChild(dt);
        if (id && /^\d+$/.test(id)) {
            var a = document.createElement("a");
            a.className = "person-link";
            a.href = "/people/teacher/" + id;
            var img = document.createElement("img");
            img.className = "avatar-img avatar-sm";
            img.src = "/photos/teacher/" + id;
            img.alt = "";
            img.width = img.height = 32;
            a.appendChild(img);
            var span = document.createElement("span");
            span.textContent = name;
            a.appendChild(span);
            row.appendChild(a);
        } else {
            var v = document.createElement("span");
            v.textContent = name;
            row.appendChild(v);
        }
        return row;
    }

    function textRow(label, value, cls) {
        var row = document.createElement("div");
        row.className = "lc-row" + (cls ? " " + cls : "");
        var dt = document.createElement("span");
        dt.className = "lc-label";
        dt.textContent = label;
        var dd = document.createElement("span");
        dd.textContent = value;
        row.appendChild(dt);
        row.appendChild(dd);
        return row;
    }

    function openCard(lesson) {
        closeCard();
        var d = lesson.dataset;
        card = document.createElement("div");
        card.className = "lesson-card " + (lesson.className.match(/\b(LEC|PRAC|LAB)\b/) || [""])[0];
        card.setAttribute("role", "dialog");
        card.setAttribute("aria-label", d.discipline || "Заняття");
        var head = document.createElement("div");
        head.className = "lc-head";
        var type = document.createElement("span");
        type.className = "tag";
        type.textContent = d.type || "";
        head.appendChild(type);
        if (d.status) {
            var st = document.createElement("span");
            st.className = "badge " + ({ conducted: "badge-ok", cancelled: "badge-danger", replaced: "badge-warn" }[d.statusCode] || "");
            st.textContent = d.status;
            head.appendChild(st);
        }
        var x = document.createElement("button");
        x.type = "button";
        x.className = "icon-btn lc-close";
        x.title = "Закрити";
        x.appendChild(svgIcon("#i-close"));
        x.addEventListener("click", closeCard);
        head.appendChild(x);
        card.appendChild(head);
        var title = document.createElement("h3");
        title.textContent = d.discipline || "";
        card.appendChild(title);
        if (d.when) { card.appendChild(textRow("Коли", d.when)); }
        if (d.group) { card.appendChild(textRow("Група", d.group)); }
        if (d.room) { card.appendChild(textRow("Аудиторія", d.room)); }
        if (d.teacher) { card.appendChild(personRow(d.substitute ? "За розкладом" : "Викладач", d.teacher, d.teacherId)); }
        if (d.substitute) { card.appendChild(personRow("Замінює", d.substitute, d.substituteId)); }
        if (d.reason) { card.appendChild(textRow("Причина", d.reason, "lc-reason")); }
        document.body.appendChild(card);

        // Поруч із блоком заняття (на телефоні — знизу екрана, див. CSS)
        var r = lesson.getBoundingClientRect();
        var w = card.offsetWidth, h = card.offsetHeight;
        var left = Math.min(Math.max(12, r.left + r.width / 2 - w / 2), window.innerWidth - w - 12);
        var top = r.bottom + 10;
        if (top + h > window.innerHeight - 12) {
            top = Math.max(12, r.top - h - 10);
        }
        card.style.left = left + "px";
        card.style.top = top + "px";
        card.style.transformOrigin = (r.left + r.width / 2 - left) + "px " + (top > r.top ? "0" : "100%");
        cardFor = lesson;
        lesson.classList.add("is-carded");
        x.focus({ preventScroll: true });
    }

    document.addEventListener("click", function (e) {
        var lesson = e.target.closest && e.target.closest("[data-card]");
        if (lesson && !e.target.closest("form, a, button, select, input")) {
            if (cardFor === lesson) {
                closeCard();
            } else {
                openCard(lesson);
            }
            return;
        }
        if (card && !card.contains(e.target)) {
            closeCard();
        }
    });
    document.addEventListener("keydown", function (e) {
        if (e.key === "Escape" && card) {
            var back = cardFor;
            closeCard();
            if (back) {
                back.focus();
            }
        } else if ((e.key === "Enter" || e.key === " ") && e.target.matches && e.target.matches("[data-card]")) {
            e.preventDefault();
            openCard(e.target);
        }
    });
    window.addEventListener("resize", closeCard);
    window.addEventListener("scroll", closeCard, { passive: true });

    // ------------------------------------------------------------- дії без перезавантаження (form[data-ajax])
    // Форма надсилається як завжди (POST → redirect → нова сторінка), але у фоні: з відповіді беруться
    // лише змінений рядок журналу, блок заняття в сітці, тости й лічильники меню. Логіку відображення
    // не дублюємо — її, як і раніше, рендерить сервер. Без JavaScript форма працює звичайно.
    function swapFrom(doc, selector) {
        var fresh = doc.querySelector(selector);
        document.querySelectorAll(selector).forEach(function (old) {
            if (!fresh) {
                return;
            }
            var node = document.importNode(fresh, true);
            old.replaceWith(node);
            node.classList.add("is-updated");
            var table = node.closest && node.closest("table");
            if (table && !table.classList.contains("grid")) {
                labelTable(table);
            }
        });
    }

    document.addEventListener("submit", function (e) {
        var form = e.target;
        if (!form.matches || !form.matches("form[data-ajax]") || form.hasAttribute("data-confirm") || !window.fetch) {
            return;
        }
        e.preventDefault();
        var body = new FormData(form);
        if (e.submitter && e.submitter.name) {
            body.append(e.submitter.name, e.submitter.value);
        }
        var holder = form.closest("[data-lesson-id]");
        var id = holder && holder.getAttribute("data-lesson-id");
        if (holder) {
            holder.classList.add("is-busy");
        }
        form.querySelectorAll("button").forEach(function (b) { b.disabled = true; });
        fetch(form.action, { method: "POST", body: body, credentials: "same-origin" })
            .then(function (r) {
                if (!r.ok) {
                    throw new Error(String(r.status));
                }
                return r.text();
            })
            .then(function (html) {
                var doc = new DOMParser().parseFromString(html, "text/html");
                doc.querySelectorAll(".alert[data-toast]").forEach(function (a) { showToast(document.importNode(a, true)); });
                if (id) {
                    swapFrom(doc, "tr[data-lesson-id='" + id + "']");
                    swapFrom(doc, ".lesson[data-lesson-id='" + id + "']");
                }
                // лічильники бічного меню
                doc.querySelectorAll(".side-nav .nav-link").forEach(function (fresh) {
                    var href = fresh.getAttribute("href");
                    var mine = href && document.querySelector(".side-nav .nav-link[href='" + href + "']");
                    if (!mine) {
                        return;
                    }
                    var oldCount = mine.querySelector(".nav-count");
                    var newCount = fresh.querySelector(".nav-count");
                    if (oldCount) {
                        oldCount.remove();
                    }
                    if (newCount) {
                        mine.appendChild(document.importNode(newCount, true));
                    }
                });
            })
            .catch(function () {
                form.removeAttribute("data-ajax");
                form.submit();
            })
            .finally(function () {
                if (holder) {
                    holder.classList.remove("is-busy");
                }
            });
    });

    // ------------------------------------------------------------- друк: завжди у світлій темі
    var themeBeforePrint = null;
    window.addEventListener("beforeprint", function () {
        themeBeforePrint = root.getAttribute("data-theme");
        root.setAttribute("data-theme", "light");
    });
    window.addEventListener("afterprint", function () {
        if (themeBeforePrint) {
            root.setAttribute("data-theme", themeBeforePrint);
        }
    });
    document.querySelectorAll("[data-print]").forEach(function (button) {
        button.addEventListener("click", function () { window.print(); });
    });

    // ------------------------------------------------------------- тости з повідомлень сервера (TempData)
    var toasts = document.querySelector("[data-toasts]");

    function dismiss(alert) {
        if (alert.classList.contains("is-leaving")) {
            return;
        }
        alert.classList.add("is-leaving");
        var remove = function () { alert.remove(); };
        alert.addEventListener("animationend", remove, { once: true });
        window.setTimeout(remove, 400);
    }

    function showToast(alert) {
        if (!toasts) {
            return;
        }
        {
            toasts.appendChild(alert);
            var close = document.createElement("button");
            close.type = "button";
            close.className = "icon-btn toast-close";
            close.title = "Закрити";
            close.appendChild(svgIcon("#i-close"));
            close.addEventListener("click", function () { dismiss(alert); });
            alert.appendChild(close);

            // Успіх зникає сам (6 с, пауза під курсором); помилки й попередження — лише вручну
            if (alert.classList.contains("alert-ok") && !alert.querySelector(".secret") && alert.animate) {
                var timer = document.createElement("span");
                timer.className = "toast-timer";
                alert.appendChild(timer);
                var run = timer.animate([{ transform: "scaleX(1)" }, { transform: "scaleX(0)" }], { duration: 6000, fill: "forwards" });
                run.onfinish = function () { dismiss(alert); };
                alert.addEventListener("mouseenter", function () { run.pause(); });
                alert.addEventListener("mouseleave", function () { run.play(); });
                alert.addEventListener("focusin", function () { run.pause(); });
            }
        }
    }
    window.ttToast = showToast;
    document.querySelectorAll(".alert[data-toast]").forEach(showToast);

    // Новий пароль: кнопка «Скопіювати»
    document.querySelectorAll(".secret").forEach(function (secret) {
        var code = secret.querySelector("code");
        if (!code || !navigator.clipboard) {
            return;
        }
        var button = document.createElement("button");
        button.type = "button";
        button.className = "btn btn-sm";
        button.appendChild(svgIcon("#i-copy"));
        var label = document.createElement("span");
        label.textContent = "Скопіювати";
        button.appendChild(label);
        button.addEventListener("click", function () {
            navigator.clipboard.writeText(code.textContent).then(function () {
                label.textContent = "Скопійовано";
            });
        });
        secret.appendChild(button);
    });

    // ------------------------------------------------------------- «дзвінок»: поточна пара й відлік
    var bell = document.querySelector("[data-bell]");

    var kyivFormat = (function () {
        var options = { hour: "2-digit", minute: "2-digit", second: "2-digit", weekday: "short", hourCycle: "h23" };
        try {
            return new Intl.DateTimeFormat("en-GB", Object.assign({ timeZone: "Europe/Kyiv" }, options));
        } catch (e) {
            try {
                return new Intl.DateTimeFormat("en-GB", Object.assign({ timeZone: "Europe/Kiev" }, options));
            } catch (e2) {
                return new Intl.DateTimeFormat("en-GB", options);
            }
        }
    })();

    function kyivNow() {
        var parts = {};
        kyivFormat.formatToParts(new Date()).forEach(function (p) { parts[p.type] = p.value; });
        return {
            minutes: Number(parts.hour) * 60 + Number(parts.minute) + Number(parts.second) / 60,
            sunday: parts.weekday === "Sun"
        };
    }

    function toMinutes(hhmm) {
        var p = hhmm.split(":");
        return Number(p[0]) * 60 + Number(p[1]);
    }

    function hhmm(minutes) {
        var h = Math.floor(minutes / 60), m = Math.round(minutes % 60);
        return (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m;
    }

    function duration(minutes) {
        var total = Math.max(1, Math.ceil(minutes));
        var h = Math.floor(total / 60), m = total % 60;
        return h > 0 ? h + " год" + (m > 0 ? " " + m + " хв" : "") : m + " хв";
    }

    function ordinal(n) {
        return n + (n === 3 ? "-я" : "-а");
    }

    var pairs = [];
    if (bell) {
        (bell.getAttribute("data-pairs") || "").split(";").forEach(function (chunk) {
            var p = chunk.split(",");
            if (p.length === 3) {
                pairs.push({ no: Number(p[0]), start: toMinutes(p[1]), end: toMinutes(p[2]) });
            }
        });
    }

    // Поточний стан дня: пара, перерва або поза парами
    function bellState() {
        var now = kyivNow();
        var teaching = bell && bell.getAttribute("data-teaching") === "1";
        if (pairs.length === 0) {
            return { kind: "idle", title: "Розклад дзвінків", time: "" };
        }
        if (now.sunday) {
            return { kind: "idle", title: "Сьогодні неділя", time: "Перша пара в понеділок о " + hhmm(pairs[0].start) };
        }
        if (!teaching) {
            return { kind: "idle", title: "Занять за розкладом немає", time: "Канікули, сесія або поза семестром" };
        }
        var t = now.minutes;
        if (t < pairs[0].start) {
            return { kind: "idle", title: "Перша пара о " + hhmm(pairs[0].start), time: "до дзвінка " + duration(pairs[0].start - t) };
        }
        for (var i = 0; i < pairs.length; i++) {
            var p = pairs[i];
            if (t >= p.start && t < p.end) {
                return {
                    kind: "pair", pair: p.no, title: ordinal(p.no) + " пара",
                    time: hhmm(p.start) + " – " + hhmm(p.end) + ", ще " + duration(p.end - t),
                    progress: (t - p.start) / (p.end - p.start)
                };
            }
            var next = pairs[i + 1];
            if (next && t >= p.end && t < next.start) {
                return {
                    kind: "break", title: "Перерва",
                    time: ordinal(next.no) + " пара о " + hhmm(next.start) + ", за " + duration(next.start - t),
                    progress: (t - p.end) / (next.start - p.end)
                };
            }
        }
        return { kind: "idle", title: "Пари закінчилися", time: "Остання — до " + hhmm(pairs[pairs.length - 1].end) };
    }

    function renderBell() {
        var state = bellState();
        if (bell) {
            bell.classList.toggle("is-pair", state.kind === "pair");
            bell.classList.toggle("is-break", state.kind === "break");
            bell.classList.toggle("is-idle", state.kind === "idle");
            bell.querySelector("[data-bell-title]").textContent = state.title;
            bell.querySelector("[data-bell-time]").textContent = state.time;
            bell.querySelector("[data-bell-bar]").style.width = Math.round((state.progress || 0) * 100) + "%";
            var badge = bell.querySelector("[data-bell-badge]");
            badge.textContent = "";
            if (state.kind === "pair") {
                badge.textContent = String(state.pair);
            } else {
                badge.appendChild(svgIcon("#i-bell"));
            }
            bell.title = bell.querySelector(".bell-week").textContent + ". " + state.title + (state.time ? ", " + state.time : "");
        }
        // Дзеркало «дзвінка» на сторінці огляду
        document.querySelectorAll("[data-bell-mirror]").forEach(function (m) {
            m.textContent = state.kind === "pair" ? "Зараз " + state.title + ", " + state.time
                : state.title + (state.time ? ", " + state.time : "");
        });

        // Сітка розкладу: клітинка «зараз» — сьогоднішній стовпець, поточна пара
        document.querySelectorAll("td.is-now, .agenda-row.is-now, .db-row.is-now").forEach(function (n) { n.classList.remove("is-now"); });
        if (state.kind === "pair") {
            document.querySelectorAll("tr[data-pair='" + state.pair + "'] > td.today").forEach(function (td) {
                td.classList.add("is-now");
            });
            document.querySelectorAll(".agenda-day.today .agenda-row[data-pair='" + state.pair + "'], .db-row[data-pair='" + state.pair + "']").forEach(function (row) {
                row.classList.add("is-now");
            });
        }
    }

    window.ttKyivNow = kyivNow;
    if (bell) {
        renderBell();
        window.setInterval(renderBell, 20000);
    }

    // ------------------------------------------------------------- палітра команд
    var palette = document.querySelector("[data-palette]");
    var paletteInput = palette && palette.querySelector("[data-palette-input]");
    var paletteList = palette && palette.querySelector("[data-palette-list]");
    var items = [];
    var visible = [];
    var selected = 0;

    function normalize(text) {
        return (text || "").toLowerCase().replace(/[’ʼ`]/g, "'").replace(/\s+/g, " ").trim();
    }

    function iconOf(element, fallback) {
        var use = element.querySelector("use");
        return use ? use.getAttribute("href") : fallback;
    }

    function collect() {
        var list = [];
        document.querySelectorAll(".side-nav .nav-group").forEach(function (group) {
            var heading = group.querySelector(".nav-heading");
            var recent = group.classList.contains("nav-recent");
            group.querySelectorAll("a").forEach(function (a) {
                var label = a.querySelector(".nav-link > span:not(.nav-count), b");
                var text = (label ? label.textContent : a.textContent).trim();
                var sub = a.closest(".nav-sub");
                var parent = sub && sub.closest(".nav-item").querySelector(".nav-link > span:not(.nav-count)");
                list.push({
                    group: recent ? "Нещодавні" : "Розділи",
                    label: parent ? parent.textContent.trim() + ": " + text.toLowerCase() : text,
                    keywords: (heading ? heading.textContent : "") + " " + (a.title || ""),
                    icon: iconOf(a, parent ? iconOf(sub.closest(".nav-item"), "#i-arrow-enter") : "#i-arrow-enter"),
                    note: a.classList.contains("active") ? "поточний" : "",
                    run: function () { window.location.assign(a.href); }
                });
            });
        });
        document.querySelectorAll("main [data-command]").forEach(function (el) {
            list.push({
                group: "На цій сторінці", label: el.getAttribute("data-command"), keywords: "",
                icon: iconOf(el, "#i-arrow-enter"),
                note: el.hasAttribute("data-nav-prev") ? "←" : el.hasAttribute("data-nav-next") ? "→" : "",
                run: function () { el.click(); }
            });
        });
        list.push(
            { group: "Налаштування", label: "Світла тема", keywords: "тема оформлення день", icon: "#i-sun",
              note: read("tt-theme") === "light" ? "увімкнено" : "", run: function () { setTheme("light"); } },
            { group: "Налаштування", label: "Темна тема", keywords: "тема оформлення ніч", icon: "#i-moon",
              note: read("tt-theme") === "dark" ? "увімкнено" : "", run: function () { setTheme("dark"); } },
            { group: "Налаштування", label: "Тема як у системі", keywords: "тема оформлення автоматично", icon: "#i-monitor",
              note: (read("tt-theme") || "system") === "system" ? "увімкнено" : "", run: function () { setTheme("system"); } }
        );
        if (collapseButton && window.matchMedia("(min-width: 1001px)").matches) {
            list.push({ group: "Налаштування", label: root.getAttribute("data-sidebar") === "collapsed" ? "Розгорнути меню" : "Згорнути меню",
                        keywords: "бічне меню панель", icon: "#i-sidebar", note: "", run: toggleCollapse });
        }
        list.push({ group: "Налаштування", label: "Огляд можливостей (демо-тур)", keywords: "тур допомога можливості", icon: "#i-sparkles",
                    note: "", run: function () { window.setTimeout(startTour, 150); } });
        list.push({ group: "Налаштування", label: "Надрукувати сторінку", keywords: "друк pdf", icon: "#i-printer", note: "",
                    run: function () { window.print(); } });
        var logout = document.querySelector("[data-logout-form]");
        if (logout) {
            list.push({ group: "Налаштування", label: "Вийти з облікового запису", keywords: "вихід logout", icon: "#i-logout", note: "",
                        run: function () { logout.requestSubmit(); } });
        }
        return list;
    }

    function filter(query) {
        var q = normalize(query);
        if (!q) {
            return items.slice();
        }
        var tokens = q.split(" ");
        return items
            .map(function (item) {
                var label = normalize(item.label);
                var haystack = label + " " + normalize(item.keywords) + " " + normalize(item.group);
                if (!tokens.every(function (t) { return haystack.indexOf(t) >= 0; })) {
                    return null;
                }
                return { item: item, score: label.indexOf(q) === 0 ? 0 : label.indexOf(q) > 0 ? 1 : 2 };
            })
            .filter(Boolean)
            .sort(function (a, b) { return a.score - b.score; })
            .map(function (x) { return x.item; });
    }

    function render() {
        visible = filter(paletteInput.value);
        selected = Math.min(selected, Math.max(visible.length - 1, 0));
        paletteList.textContent = "";
        if (visible.length === 0) {
            var empty = document.createElement("li");
            empty.className = "palette-empty";
            empty.textContent = "Нічого не знайдено. Спробуйте назву розділу, наприклад «журнал» або «тема».";
            paletteList.appendChild(empty);
            paletteInput.removeAttribute("aria-activedescendant");
            return;
        }
        var lastGroup = null;
        var grouped = !paletteInput.value.trim();
        visible.forEach(function (item, index) {
            if (grouped && item.group !== lastGroup) {
                var heading = document.createElement("li");
                heading.className = "palette-group";
                heading.setAttribute("role", "presentation");
                heading.textContent = item.group;
                paletteList.appendChild(heading);
                lastGroup = item.group;
            }
            var li = document.createElement("li");
            li.className = "palette-item";
            li.id = "palette-item-" + index;
            li.setAttribute("role", "option");
            li.style.setProperty("--i", Math.min(index, 14));
            li.setAttribute("aria-selected", index === selected ? "true" : "false");
            li.appendChild(svgIcon(item.icon));
            var label = document.createElement("span");
            label.textContent = item.label;
            li.appendChild(label);
            if (item.note) {
                var note = document.createElement("span");
                note.className = "hint-key";
                note.textContent = item.note;
                li.appendChild(note);
            }
            li.addEventListener("mousemove", function () {
                if (selected !== index) {
                    selected = index;
                    highlight();
                }
            });
            li.addEventListener("click", function () { execute(index); });
            paletteList.appendChild(li);
        });
        highlight();
    }

    function highlight() {
        paletteList.querySelectorAll(".palette-item").forEach(function (li) {
            var on = li.id === "palette-item-" + selected;
            li.setAttribute("aria-selected", on ? "true" : "false");
            if (on) {
                li.scrollIntoView({ block: "nearest" });
                paletteInput.setAttribute("aria-activedescendant", li.id);
            }
        });
    }

    function execute(index) {
        var item = visible[index];
        if (!item) {
            return;
        }
        palette.close();
        item.run();
    }

    function openPalette() {
        if (!palette || palette.open) {
            return;
        }
        closeDrawer();
        items = collect();
        selected = 0;
        paletteInput.value = "";
        paletteList.classList.add("is-opening");
        render();
        window.setTimeout(function () { paletteList.classList.remove("is-opening"); }, 700);
        palette.showModal();
        paletteInput.focus();
    }

    if (palette) {
        document.querySelectorAll("[data-palette-open]").forEach(function (b) { b.addEventListener("click", openPalette); });
        paletteInput.addEventListener("input", function () { selected = 0; render(); });
        paletteInput.addEventListener("keydown", function (e) {
            if (e.key === "ArrowDown") {
                e.preventDefault();
                selected = visible.length ? (selected + 1) % visible.length : 0;
                highlight();
            } else if (e.key === "ArrowUp") {
                e.preventDefault();
                selected = visible.length ? (selected - 1 + visible.length) % visible.length : 0;
                highlight();
            } else if (e.key === "Enter") {
                e.preventDefault();
                execute(selected);
            }
        });
        // Клік по затемненому тлу закриває палітру
        palette.addEventListener("click", function (e) {
            if (e.target === palette) {
                palette.close();
            }
        });
    }

    // ------------------------------------------------------------- демо-тур «Огляд можливостей»
    var TOUR = [
        [".side-nav", "Бічне меню", "Розділи вашої ролі. Підрозділи розгортаються, лічильники беруться з БД (скасування сьогодні, нерозподілені години, понад норму), унизу — нещодавні сторінки."],
        ["[data-bell]", "Дзвінок", "Поточна пара чи перерва й відлік до дзвінка за київським часом. Клітинка «зараз» підсвічується й у сітці розкладу."],
        [".search-trigger", "Палітра команд", "Ctrl+K або / — перехід до будь-якого розділу, дії сторінки, тема, друк і вихід без миші."],
        ["[data-theme-toggle]", "Світла й темна теми", "Нова тема розходиться колом від кнопки, вибір запам'ятовується."],
        [".dash-clock", "Годинник-табло", "Перекидні 3D-цифри, як на табло розкладу; хвилини змінюються наживо."],
        [".board", "Табло семестру", "Показники семестру з представлень бази даних."],
        [".day-bars", "Пари сьогодні", "Смуга на кожну пару: скільки занять і в якому вони стані. Поточна пара підсвічена."],
        [".heatmap", "Аудиторії", "Теплова карта: яка частка аудиторій зайнята в кожній клітинці розкладу семестру."],
        [".dash-events", "Події дня", "Скасування з причинами й заміни на сьогодні."],
        [".profile-card", "Мій профіль", "Фото (браузер обрізає й стискає його перед завантаженням) і власні контакти; права перевіряє БД."],
        [".week-nav", "Навігація", "Стрілки ← → на клавіатурі гортають тижні чи дні; тут же експорт у календар (.ics) і друк."],
        [".grid .lesson[data-card], .agenda .lesson[data-card]", "Картка заняття", "Натисніть заняття — деталі, викладач із фото, причина скасування."],
        ["#plan-controls", "Аналіз запитів", "Дерево плану або полум'яний графік EXPLAIN ANALYZE для варіантів до й після оптимізації."]
    ];
    var tour = null;

    function visibleTarget(selector) {
        var list = document.querySelectorAll(selector);
        for (var i = 0; i < list.length; i++) {
            var r = list[i].getBoundingClientRect();
            if (r.width > 0 && r.height > 0 && getComputedStyle(list[i]).visibility !== "hidden") {
                return list[i];
            }
        }
        return null;
    }

    function endTour() {
        if (!tour) {
            return;
        }
        tour.root.classList.add("is-leaving");
        var old = tour.root;
        window.setTimeout(function () { old.remove(); }, 260);
        root.classList.remove("is-touring");
        tour = null;
    }

    function showStep(i) {
        if (!tour) {
            return;
        }
        if (i < 0 || i >= tour.steps.length) {
            endTour();
            return;
        }
        tour.index = i;
        var step = tour.steps[i];
        step.el.scrollIntoView({ block: "center", inline: "nearest", behavior: reducedMotion.matches ? "auto" : "smooth" });
        tour.title.textContent = step.title;
        tour.text.textContent = step.text;
        tour.count.textContent = (i + 1) + " з " + tour.steps.length;
        tour.back.disabled = i === 0;
        tour.next.textContent = i === tour.steps.length - 1 ? "Готово" : "Далі";
        tour.tip.classList.remove("is-in");
        window.setTimeout(function () {
            if (!tour) {
                return;
            }
            var r = step.el.getBoundingClientRect();
            var pad = 8;
            var spot = tour.spot.style;
            spot.left = (r.left - pad) + "px";
            spot.top = (r.top - pad) + "px";
            spot.width = (r.width + pad * 2) + "px";
            spot.height = (r.height + pad * 2) + "px";
            var tw = tour.tip.offsetWidth, th = tour.tip.offsetHeight;
            var below = r.bottom + pad + 14;
            var top = below + th < window.innerHeight - 12 ? below : Math.max(12, r.top - pad - 14 - th);
            if (top + th > window.innerHeight - 12) {
                top = Math.max(12, window.innerHeight - th - 12);
            }
            var left = Math.min(Math.max(12, r.left + r.width / 2 - tw / 2), window.innerWidth - tw - 12);
            tour.tip.style.left = left + "px";
            tour.tip.style.top = top + "px";
            tour.tip.classList.add("is-in");
            tour.next.focus({ preventScroll: true });
        }, reducedMotion.matches ? 0 : 380);
    }

    function startTour() {
        if (tour) {
            return;
        }
        closeDrawer();
        var steps = TOUR.map(function (s) { return { el: visibleTarget(s[0]), title: s[1], text: s[2] }; })
                        .filter(function (s) { return s.el; });
        if (steps.length === 0) {
            return;
        }
        var box = document.createElement("div");
        box.className = "tour";
        box.setAttribute("role", "dialog");
        box.setAttribute("aria-label", "Огляд можливостей");
        var spot = document.createElement("div");
        spot.className = "tour-spot";
        var tip = document.createElement("div");
        tip.className = "tour-tip";
        var count = document.createElement("span");
        count.className = "tour-count";
        var title = document.createElement("h3");
        var text = document.createElement("p");
        var bar = document.createElement("div");
        bar.className = "tour-bar";
        var skip = document.createElement("button");
        skip.type = "button";
        skip.className = "btn-link small";
        skip.textContent = "Завершити";
        var back = document.createElement("button");
        back.type = "button";
        back.className = "btn btn-sm";
        back.textContent = "Назад";
        var next = document.createElement("button");
        next.type = "button";
        next.className = "btn btn-sm btn-primary";
        bar.appendChild(skip);
        bar.appendChild(back);
        bar.appendChild(next);
        tip.appendChild(count);
        tip.appendChild(title);
        tip.appendChild(text);
        tip.appendChild(bar);
        box.appendChild(spot);
        box.appendChild(tip);
        document.body.appendChild(box);
        root.classList.add("is-touring");
        tour = { root: box, spot: spot, tip: tip, title: title, text: text, count: count, back: back, next: next, steps: steps, index: 0 };
        skip.addEventListener("click", endTour);
        back.addEventListener("click", function () { showStep(tour.index - 1); });
        next.addEventListener("click", function () { showStep(tour.index + 1); });
        box.addEventListener("click", function (e) {
            if (e.target === box || e.target === spot) {
                endTour();
            }
        });
        showStep(0);
    }

    document.querySelectorAll("[data-tour]").forEach(function (b) { b.addEventListener("click", startTour); });
    window.addEventListener("resize", function () { if (tour) { showStep(tour.index); } });
    document.addEventListener("keydown", function (e) {
        if (!tour) {
            return;
        }
        if (e.key === "Escape") {
            e.preventDefault();
            endTour();
        } else if (e.key === "ArrowRight") {
            e.preventDefault();
            showStep(tour.index + 1);
        } else if (e.key === "ArrowLeft") {
            e.preventDefault();
            showStep(tour.index - 1);
        }
    }, true);

    // ------------------------------------------------------------- гарячі клавіші
    document.addEventListener("keydown", function (e) {
        // Ctrl+K / Cmd+K — за фізичною клавішею, тож працює й в українській розкладці
        if ((e.ctrlKey || e.metaKey) && !e.altKey && e.code === "KeyK") {
            e.preventDefault();
            if (palette && palette.open) {
                palette.close();
            } else {
                openPalette();
            }
            return;
        }
        if (e.key === "Escape" && root.getAttribute("data-drawer") === "open") {
            closeDrawer();
            return;
        }
        if (e.altKey || e.ctrlKey || e.metaKey || e.shiftKey || isTyping(e.target) || (palette && palette.open) || tour) {
            return;
        }
        if (e.key === "/") {
            e.preventDefault();
            openPalette();
        } else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
            var link = document.querySelector(e.key === "ArrowLeft" ? "[data-nav-prev]" : "[data-nav-next]");
            if (link) {
                e.preventDefault();
                link.click();
            }
        }
    });
})();
