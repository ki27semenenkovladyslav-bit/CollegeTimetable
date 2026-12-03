// CollegeTimetable — мінімум JavaScript: підтвердження дій, підбір вільних аудиторій і замінювачів,
// поля форми користувача за роллю. Текст із даних — лише через textContent.
(function () {
    "use strict";

    // Підтвердження для форм з атрибутом data-confirm
    document.addEventListener("submit", function (e) {
        var form = e.target;
        var message = form.getAttribute && form.getAttribute("data-confirm");
        if (message && !window.confirm(message)) {
            e.preventDefault();
        }
    });

    // Форма постановки заняття: вільні придатні аудиторії з БД (fn_free_rooms_for)
    var slotForm = document.getElementById("slot-form");
    if (slotForm) {
        var url = slotForm.getAttribute("data-rooms-url");
        var roomSelect = slotForm.elements["classroomId"];
        var reload = function () {
            var params = new URLSearchParams({
                workloadId: slotForm.elements["workloadId"].value,
                day: slotForm.elements["day"].value,
                pair: slotForm.elements["pair"].value,
                weeks: slotForm.elements["weeks"].value
            });
            roomSelect.innerHTML = "<option value=''>завантаження…</option>";
            fetch(url + "?" + params.toString(), { headers: { "Accept": "application/json" } })
                .then(function (r) { return r.ok ? r.json() : []; })
                .then(function (rooms) {
                    roomSelect.innerHTML = rooms.length
                        ? ""
                        : "<option value=''>немає вільних придатних аудиторій</option>";
                    rooms.forEach(function (room) {
                        var option = document.createElement("option");
                        option.value = room.classroomId;
                        option.textContent = room.label + " · " + room.roomType + ", " + room.capacity + " місць";
                        roomSelect.appendChild(option);
                    });
                });
        };
        ["workloadId", "day", "pair", "weeks"].forEach(function (name) {
            slotForm.elements[name].addEventListener("change", reload);
        });
        reload();
    }

    // Журнал: хто може замінити викладача (fn_substitute_candidates) — завантажується при відкритті.
    // Спершу — лише викладачі тієї самої циклової комісії; решту показує кнопка «Показати всіх».
    function fillCandidates(select, list, placeholder) {
        select.textContent = "";
        var first = document.createElement("option");
        first.value = "";
        first.textContent = list.length ? placeholder : "немає вільних викладачів";
        select.appendChild(first);
        list.forEach(function (c) {
            var option = document.createElement("option");
            option.value = c.teacherId;
            option.textContent = c.shortName + (c.sameCommission ? " · та сама комісія" : "");
            select.appendChild(option);
        });
    }

    document.querySelectorAll("details[data-candidates-url]").forEach(function (details) {
        details.addEventListener("toggle", function () {
            if (!details.open || details.getAttribute("data-loaded")) {
                return;
            }
            details.setAttribute("data-loaded", "1");
            var select = details.querySelector("select[name=substituteId]");
            fetch(details.getAttribute("data-candidates-url"), { headers: { "Accept": "application/json" } })
                .then(function (r) { return r.ok ? r.json() : []; })
                .then(function (list) {
                    var same = list.filter(function (c) { return c.sameCommission; });
                    if (same.length === 0 || same.length === list.length) {
                        fillCandidates(select, list, same.length === 0 && list.length
                            ? "— вільних у комісії немає, усі викладачі —" : "— оберіть викладача —");
                        return;
                    }
                    fillCandidates(select, same, "— викладачі комісії —");
                    var all = document.createElement("button");
                    all.type = "button";
                    all.className = "btn-link small replace-all";
                    all.textContent = "Показати всіх (" + list.length + ")";
                    all.addEventListener("click", function () {
                        fillCandidates(select, list, "— усі вільні викладачі —");
                        all.remove();
                        select.focus();
                    });
                    select.insertAdjacentElement("afterend", all);
                });
        });
    });

    // Випадне меню навігації: закривається кліком поза ним або клавішею Esc
    var navMenus = document.querySelectorAll("[data-nav-menu]");
    if (navMenus.length) {
        document.addEventListener("click", function (e) {
            navMenus.forEach(function (menu) {
                if (menu.open && !menu.contains(e.target)) {
                    menu.open = false;
                }
            });
        });
        document.addEventListener("keydown", function (e) {
            if (e.key === "Escape") {
                navMenus.forEach(function (menu) { menu.open = false; });
            }
        });
    }

    // Форма користувача: викладач — лише для ролі «викладач», група — лише для «студент»
    var roleForm = document.querySelector("[data-role-form]");
    if (roleForm) {
        var roleSelect = roleForm.querySelector("[data-role-select]");
        var sync = function () {
            var role = roleSelect ? roleSelect.value : "";
            roleForm.querySelectorAll("[data-show-for]").forEach(function (block) {
                var show = block.getAttribute("data-show-for") === role;
                block.hidden = !show;
                block.querySelectorAll("select, input").forEach(function (el) { el.disabled = !show; });
            });
        };
        if (roleSelect) {
            roleSelect.addEventListener("change", sync);
        }
        sync();
    }

    // Генерація пароля (crypto.getRandomValues), поле стає видимим, щоб пароль можна було передати
    document.querySelectorAll("[data-generate-password]").forEach(function (button) {
        button.addEventListener("click", function () {
            var input = button.form.querySelector("[data-password]");
            var alphabet = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
            var bytes = new Uint32Array(12);
            window.crypto.getRandomValues(bytes);
            var value = "";
            for (var i = 0; i < bytes.length; i++) {
                value += alphabet.charAt(bytes[i] % alphabet.length);
            }
            input.type = "text";
            input.value = value;
            input.select();
        });
    });
})();
