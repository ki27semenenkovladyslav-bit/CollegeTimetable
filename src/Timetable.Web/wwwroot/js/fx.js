// CollegeTimetable — ефекти інтерфейсу: табло з перекидними цифрами (split-flap) і годинник-табло,
// 3D-нахил карток за курсором, поява блоків і рядків, «розкладання» занять у сітці, паралакс 3D-сцен,
// «пігулка» активного пункту меню, хвиля від натискання, смужка завантаження сторінки.
// Усе вимикається системним налаштуванням «менше руху» (prefers-reduced-motion); текст — лише textContent.
(function () {
    "use strict";

    var reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    var finePointer = window.matchMedia("(pointer: fine)").matches;
    var main = document.getElementById("content");

    function el(tag, className, text) {
        var node = document.createElement(tag);
        if (className) {
            node.className = className;
        }
        if (text !== undefined) {
            node.textContent = text;
        }
        return node;
    }

    // ------------------------------------------------------------- табло: перекидні цифри
    var DIGITS = "0123456789";

    function half(className, ch) {
        var h = el("span", "ft-half " + className);
        h.appendChild(el("i", null, ch));
        return h;
    }

    function setHalf(h, ch) {
        h.firstChild.textContent = ch;
    }

    function makeTile(ch) {
        var tile = el("span", "ft");
        tile.setAttribute("aria-hidden", "true");
        var top = half("ft-top", ch), bottom = half("ft-bottom", ch);
        var leaf = el("span", "ft-leaf");
        var front = half("ft-front", ch), back = half("ft-back", ch);
        leaf.appendChild(front);
        leaf.appendChild(back);
        tile.appendChild(top);
        tile.appendChild(bottom);
        tile.appendChild(leaf);
        tile._parts = { top: top, bottom: bottom, leaf: leaf, front: front, back: back };
        tile._ch = ch;
        return tile;
    }

    // Миттєво показати символ (без анімації): прихована вкладка, страховка або «менше руху»
    function settle(tile, ch) {
        if (tile._anim) {
            tile._anim.cancel();
            tile._anim = null;
        }
        ["top", "bottom", "front", "back"].forEach(function (k) { setHalf(tile._parts[k], ch); });
        tile._ch = ch;
    }

    // Один перекид пластини: верхня половина нового символу відкривається, стулка падає вниз.
    // gen — «покоління» анімації пластини: новіша команда скасовує старішу.
    function flip(tile, next, duration, gen) {
        var p = tile._parts, cur = tile._ch;
        if (cur === next || gen !== tile._gen) {
            return Promise.resolve();
        }
        if (document.hidden) {
            settle(tile, next);
            return Promise.resolve();
        }
        setHalf(p.top, next);
        setHalf(p.bottom, cur);
        setHalf(p.front, cur);
        setHalf(p.back, next);
        var anim = p.leaf.animate(
            [{ transform: "rotateX(0deg)" }, { transform: "rotateX(-180deg)" }],
            { duration: duration, easing: duration > 120 ? "cubic-bezier(.45,.05,.55,.95)" : "linear" });
        tile._anim = anim;
        var done = function () {
            if (gen === tile._gen && tile._anim === anim) {
                tile._anim = null;
                setHalf(p.bottom, next);
                setHalf(p.front, next);
                tile._ch = next;
            }
        };
        return anim.finished.then(done, done);
    }

    // Прокрутка цифр до потрібної, як на справжньому табло: кілька швидких перекидів і останній повільний.
    // Страховка: якщо анімацію призупинено (фонова вкладка), за таймером пластина все одно показує ціль.
    function spinTo(tile, target, delay, steps) {
        var gen = tile._gen = (tile._gen || 0) + 1;
        var sequence = [];
        var idx = Math.max(0, DIGITS.indexOf(tile._ch));
        for (var i = 0; i < steps; i++) {
            idx = (idx + 1) % 10;
            sequence.push(DIGITS.charAt(idx));
        }
        while (DIGITS.charAt(idx) !== target) {
            idx = (idx + 1) % 10;
            sequence.push(DIGITS.charAt(idx));
        }
        window.setTimeout(function () {
            if (gen === tile._gen && tile._ch !== target) {
                tile._gen++;
                settle(tile, target);
            }
        }, delay + sequence.length * 70 + 1600);
        window.setTimeout(function () {
            var chain = Promise.resolve();
            sequence.forEach(function (ch, n) {
                var last = n === sequence.length - 1;
                chain = chain.then(function () { return flip(tile, ch, last ? 240 : 62, gen); });
            });
        }, delay);
    }

    // Будує рядок пластин для тексту; цифри — пластини, інші символи — звичайний текст
    function buildFlap(container, text, startDigit) {
        container.textContent = "";
        container.classList.add("flap-row");
        container.setAttribute("aria-label", text);
        var tiles = [];
        Array.prototype.forEach.call(text, function (ch) {
            if (DIGITS.indexOf(ch) >= 0) {
                var tile = makeTile(startDigit === undefined ? ch : startDigit);
                tile._target = ch;
                tiles.push(tile);
                allTiles.push(tile);
                container.appendChild(tile);
            } else if (/\s/.test(ch)) {
                container.appendChild(el("span", "ft-gap"));
            } else {
                var sep = el("span", "ft-sep", ch);
                sep.setAttribute("aria-hidden", "true");
                container.appendChild(sep);
            }
        });
        return tiles;
    }

    var flapIndex = 0;
    var allTiles = [];

    // Повернення на вкладку: усі пластини одразу показують поточні значення
    document.addEventListener("visibilitychange", function () {
        if (!document.hidden) {
            allTiles.forEach(function (tile) {
                if (tile._target && tile._ch !== tile._target && !tile._anim) {
                    tile._gen = (tile._gen || 0) + 1;
                    settle(tile, tile._target);
                }
            });
        }
    });

    function animateFlap(container) {
        var text = container.textContent.trim();
        if (!/\d/.test(text)) {
            return;
        }
        var base = (flapIndex++) * 140;
        if (reduced) {
            buildFlap(container, text);
            return;
        }
        var tiles = buildFlap(container, text, "0");
        tiles.forEach(function (tile, i) {
            spinTo(tile, tile._target, base + i * 90, 6 + Math.floor(Math.random() * 6));
        });
    }

    var flapTargets = document.querySelectorAll("[data-flap], .card .value");
    if (flapTargets.length) {
        if ("IntersectionObserver" in window && !reduced) {
            var flapObserver = new IntersectionObserver(function (entries) {
                entries.forEach(function (entry) {
                    if (entry.isIntersecting) {
                        flapObserver.unobserve(entry.target);
                        animateFlap(entry.target);
                    }
                });
            }, { threshold: 0.4 });
            flapTargets.forEach(function (t) { flapObserver.observe(t); });
        } else {
            flapTargets.forEach(animateFlap);
        }
    }

    // ------------------------------------------------------------- годинник-табло (київський час)
    var clock = document.querySelector("[data-clock]");
    if (clock && window.ttKyivNow) {
        var clockText = function () {
            var m = Math.floor(window.ttKyivNow().minutes);
            var h = Math.floor(m / 60), mm = m % 60;
            return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm;
        };
        var shown = clockText();
        var clockTiles = buildFlap(clock, shown, reduced ? undefined : "0");
        clock.setAttribute("aria-label", "Зараз " + shown);
        if (!reduced) {
            clockTiles.forEach(function (tile, i) { spinTo(tile, tile._target, 250 + i * 120, 4 + i * 2); });
        }
        window.setInterval(function () {
            var now = clockText();
            if (now === shown) {
                return;
            }
            var digits = now.replace(":", "");
            clockTiles.forEach(function (tile, i) {
                var ch = digits.charAt(i);
                tile._target = ch;
                if (tile._ch !== ch) {
                    var gen = tile._gen = (tile._gen || 0) + 1;
                    if (reduced) {
                        settle(tile, ch);
                    } else {
                        flip(tile, ch, 420, gen);
                    }
                }
            });
            shown = now;
            clock.setAttribute("aria-label", "Зараз " + now);
        }, 1000);
    }

    if (reduced) {
        return;
    }

    // ------------------------------------------------------------- заголовки: слова перекидаються
    document.querySelectorAll("[data-split], .page-head h1").forEach(function (h) {
        if (h.children.length || !h.textContent.trim()) {
            return;
        }
        var words = h.textContent.trim().split(/\s+/);
        h.textContent = "";
        words.forEach(function (word, i) {
            var w = el("span", "w");
            var inner = el("span", null, word);
            inner.style.setProperty("--i", i);
            w.appendChild(inner);
            h.appendChild(w);
            if (i < words.length - 1) {
                h.appendChild(document.createTextNode(" "));
            }
        });
        h.setAttribute("data-split", "");
    });

    // ------------------------------------------------------------- поява блоків, рядків і занять
    function animateRows(scope, baseDelay) {
        scope.querySelectorAll("table:not(.grid) > tbody > tr").forEach(function (tr, i) {
            if (i < 30) {
                tr.style.setProperty("--d", (baseDelay + 120 + i * 28) + "ms");
                tr.classList.add("rv-row");
            }
        });
        scope.querySelectorAll("table.grid").forEach(function (grid) {
            grid.querySelectorAll("tbody tr").forEach(function (tr, row) {
                Array.prototype.forEach.call(tr.cells, function (td, col) {
                    td.querySelectorAll(".lesson").forEach(function (lesson, k) {
                        lesson.style.setProperty("--d", (baseDelay + 150 + col * 70 + row * 45 + k * 30) + "ms");
                        lesson.classList.add("fx-in");
                    });
                });
            });
        });
    }

    var revealTargets = [];
    if (main) {
        Array.prototype.forEach.call(main.children, function (child) {
            if (child.matches(".alert, script, template, [hidden]")) {
                return;
            }
            if (child.matches(".dash-grid")) {
                Array.prototype.forEach.call(child.children, function (c) { revealTargets.push(c); });
            } else {
                revealTargets.push(child);
            }
        });
    }

    var visibleIndex = 0;
    function reveal(target) {
        if (target.classList.contains("is-in")) {
            return;
        }
        var rect = target.getBoundingClientRect();
        var initial = rect.top < window.innerHeight;
        var delay = initial ? Math.min(visibleIndex++ * 70, 700) : 0;
        target.style.setProperty("--d", delay + "ms");
        target.classList.add("is-in");
        animateRows(target, delay);
    }

    revealTargets.forEach(function (t) { t.classList.add("rv"); });
    // Перший екран — одразу (із затримкою по черзі); решта — коли хоч край блоку з'явиться у вікні.
    // Поріг 0, а не частка площі: дуже високий блок (довга таблиця) теж має з'явитися.
    var pending = revealTargets.filter(function (t) {
        var r = t.getBoundingClientRect();
        if (r.top < window.innerHeight && r.bottom > 0) {
            reveal(t);
            return false;
        }
        return true;
    });
    if ("IntersectionObserver" in window) {
        var revealObserver = new IntersectionObserver(function (entries) {
            entries.forEach(function (entry) {
                if (entry.isIntersecting) {
                    revealObserver.unobserve(entry.target);
                    reveal(entry.target);
                }
            });
        }, { threshold: 0 });
        pending.forEach(function (t) { revealObserver.observe(t); });
    } else {
        pending.forEach(reveal);
    }
    // Друк і перехід за якорем: показати все одразу
    window.addEventListener("beforeprint", function () { revealTargets.forEach(reveal); });
    window.addEventListener("hashchange", function () { revealTargets.forEach(reveal); });
    if (location.hash) {
        revealTargets.forEach(reveal);
    }

    // Списки з поступовою появою (data-stagger): номер елемента — для затримки в CSS
    document.querySelectorAll("[data-stagger]").forEach(function (list) {
        Array.prototype.forEach.call(list.children, function (item, i) { item.style.setProperty("--i", i); });
    });

    // ------------------------------------------------------------- 3D-нахил за курсором і відблиск
    function tilt(node, maxDeg) {
        node.classList.add("tilt");
        var glare = el("span", "tilt-glare");
        glare.setAttribute("aria-hidden", "true");
        node.appendChild(glare);
        var frame = 0;
        node.addEventListener("pointermove", function (e) {
            if (e.pointerType !== "mouse") {
                return;
            }
            var r = node.getBoundingClientRect();
            var px = (e.clientX - r.left) / r.width - 0.5;
            var py = (e.clientY - r.top) / r.height - 0.5;
            cancelAnimationFrame(frame);
            frame = requestAnimationFrame(function () {
                node.classList.add("is-tilting");
                node.style.setProperty("--rx", (-py * maxDeg).toFixed(2) + "deg");
                node.style.setProperty("--ry", (px * maxDeg).toFixed(2) + "deg");
                node.style.setProperty("--gx", ((px + 0.5) * 100).toFixed(1) + "%");
                node.style.setProperty("--gy", ((py + 0.5) * 100).toFixed(1) + "%");
            });
        });
        node.addEventListener("pointerleave", function () {
            cancelAnimationFrame(frame);
            node.classList.remove("is-tilting");
            node.style.setProperty("--rx", "0deg");
            node.style.setProperty("--ry", "0deg");
        });
    }

    if (finePointer) {
        document.querySelectorAll(".grid .lesson").forEach(function (n) { tilt(n, 16); });
        document.querySelectorAll(".board-cell, .card, .demo-btn, .event, .change-list li").forEach(function (n) { tilt(n, 10); });
        document.querySelectorAll(".dash-card:not(.dash-pairs), .item").forEach(function (n) { tilt(n, 2.5); });
    }

    // ------------------------------------------------------------- паралакс 3D-сцен (дошка входу, діаграма, герой)
    if (finePointer) {
        document.querySelectorAll("[data-parallax], [data-parallax-soft]").forEach(function (scene) {
            var host = scene.closest(".auth-aside, .dash-hero, .dash-card") || scene;
            var frame = 0;
            host.addEventListener("pointermove", function (e) {
                var r = host.getBoundingClientRect();
                var px = (e.clientX - r.left) / r.width - 0.5;
                var py = (e.clientY - r.top) / r.height - 0.5;
                cancelAnimationFrame(frame);
                frame = requestAnimationFrame(function () {
                    scene.style.setProperty("--px", px.toFixed(3));
                    scene.style.setProperty("--py", py.toFixed(3));
                });
            });
            host.addEventListener("pointerleave", function () {
                scene.style.setProperty("--px", "0");
                scene.style.setProperty("--py", "0");
            });
        });
    }

    // ------------------------------------------------------------- хвиля від натискання
    document.addEventListener("pointerdown", function (e) {
        var host = e.target.closest && e.target.closest(".btn, .icon-btn, .demo-btn, .search-trigger");
        if (!host || e.button !== 0) {
            return;
        }
        if (getComputedStyle(host).position === "static") {
            host.style.position = "relative";
        }
        var r = host.getBoundingClientRect();
        var size = Math.max(r.width, r.height) * 2.4;
        var wave = el("span", "ripple");
        wave.style.width = wave.style.height = size + "px";
        wave.style.left = (e.clientX - r.left - size / 2) + "px";
        wave.style.top = (e.clientY - r.top - size / 2) + "px";
        host.appendChild(wave);
        wave.addEventListener("animationend", function () { wave.remove(); });
    });

    // ------------------------------------------------------------- логотип: «поточна пара» мандрує сіткою
    document.querySelectorAll(".brand-mark .bm-now").forEach(function (now) {
        var steps = [-6.5, 0, 6.5];
        window.setInterval(function () {
            if (document.hidden) {
                return;
            }
            var dx = steps[Math.floor(Math.random() * 3)], dy = steps[Math.floor(Math.random() * 3)];
            now.style.transform = "translate(" + dx + "px," + dy + "px)";
        }, 3200);
    });

    // ------------------------------------------------------------- бічне меню: «пігулка» активного пункту
    var nav = document.querySelector(".side-nav");
    if (nav) {
        var active = nav.querySelector(".nav-link.active");
        var pill = el("span", "nav-pill");
        var hover = el("span", "nav-hover");
        pill.setAttribute("aria-hidden", "true");
        hover.setAttribute("aria-hidden", "true");
        nav.insertBefore(hover, nav.firstChild);
        nav.insertBefore(pill, nav.firstChild);

        var place = function (box, link) {
            box.style.transform = "translateY(" + link.offsetTop + "px)";
            box.style.height = link.offsetHeight + "px";
        };

        if (active) {
            nav.classList.add("has-pill");
            var saved = null;
            try { saved = JSON.parse(sessionStorage.getItem("tt-pill") || "null"); } catch (e) { saved = null; }
            sessionStorage.removeItem("tt-pill");
            if (saved) {
                pill.style.transition = "none";
                pill.style.transform = "translateY(" + saved.top + "px)";
                pill.style.height = saved.height + "px";
                requestAnimationFrame(function () {
                    requestAnimationFrame(function () {
                        pill.style.transition = "";
                        place(pill, active);
                    });
                });
            } else {
                place(pill, active);
            }
            window.addEventListener("resize", function () { place(pill, active); });
            new MutationObserver(function () { place(pill, active); })
                .observe(document.documentElement, { attributes: true, attributeFilter: ["data-sidebar"] });
            nav.addEventListener("transitionend", function () { place(pill, active); });
        } else {
            pill.remove();
        }

        nav.addEventListener("click", function (e) {
            var link = e.target.closest && e.target.closest("a");
            if (link && active) {
                try {
                    sessionStorage.setItem("tt-pill", JSON.stringify({ top: active.offsetTop, height: active.offsetHeight }));
                } catch (err) { /* без анімації переходу */ }
            }
        });
        nav.addEventListener("pointerover", function (e) {
            var link = e.target.closest && e.target.closest(".nav-link");
            if (link) {
                place(hover, link);
                hover.classList.add("is-on");
            }
        });
        nav.addEventListener("pointerleave", function () { hover.classList.remove("is-on"); });

        // Перший показ меню в сеансі: пункти «виїжджають» по черзі
        try {
            if (!sessionStorage.getItem("tt-nav-intro")) {
                sessionStorage.setItem("tt-nav-intro", "1");
                var sidebar = document.getElementById("sidebar");
                var n = 0;
                sidebar.querySelectorAll(".nav-heading, .nav-row, .nav-group > .nav-link, .bell, .sidebar-user").forEach(function (item) {
                    item.style.setProperty("--n", n++);
                });
                sidebar.classList.add("nav-intro");
                window.setTimeout(function () { sidebar.classList.remove("nav-intro"); }, 2200);
            }
        } catch (e) { /* приватний режим */ }
    }

    // ------------------------------------------------------------- смужка завантаження сторінки
    var bar = el("div", "nav-progress");
    bar.setAttribute("aria-hidden", "true");
    document.body.appendChild(bar);

    function startProgress() {
        bar.classList.remove("is-on");
        void bar.offsetWidth;
        bar.classList.add("is-on");
    }

    document.addEventListener("click", function (e) {
        var a = e.target.closest && e.target.closest("a[href]");
        if (!a || e.defaultPrevented || e.button !== 0 || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) {
            return;
        }
        if (a.target && a.target !== "_self" || a.hasAttribute("download") || a.origin !== location.origin
            || /\/ics(\?|$)/.test(a.pathname + a.search) || (a.hash && a.pathname === location.pathname && a.search === location.search)) {
            return;
        }
        startProgress();
    });
    document.addEventListener("submit", function (e) {
        // Перевірка після всіх обробників: форму могли скасувати (data-confirm у site.js)
        window.setTimeout(function () {
            if (!e.defaultPrevented && !(e.target.method === "dialog")) {
                startProgress();
            }
        }, 0);
    });
    window.addEventListener("pageshow", function () { bar.classList.remove("is-on"); });
})();
