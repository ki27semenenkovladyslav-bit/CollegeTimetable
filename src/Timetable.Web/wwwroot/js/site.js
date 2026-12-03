// CollegeTimetable — логіка сторінок: підтвердження дій, підбір вільних аудиторій і замінювачів,
// поля форми користувача за роллю (оболонка інтерфейсу — ui.js). Текст із даних — лише через textContent.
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

    // Делегування (подія toggle не спливає — слухаємо на фазі перехоплення): працює й для рядків,
    // які ui.js підміняє без перезавантаження сторінки
    document.addEventListener("toggle", function (e) {
        var details = e.target;
        if (!(details instanceof HTMLDetailsElement) || !details.hasAttribute("data-candidates-url")) {
            return;
        }
        {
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
        }
    }, true);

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
    // Фото особи: браузер обрізає зображення до квадрата 480 px і стискає в JPEG перед завантаженням
    // (у БД — до 512 КБ), одразу показує новий вигляд і надсилає форму. Без JavaScript файл
    // надсилається як є — розмір і тип перевіряють сервер і CHECK у БД.
    document.querySelectorAll("input[type=file][data-photo]").forEach(function (input) {
        input.addEventListener("change", function () {
            var file = input.files && input.files[0];
            var form = input.form;
            if (!file || !form) {
                return;
            }
            var holder = form.closest(".profile-photo, .photo-card, tr, .profile-hero") || form.parentElement;
            var preview = holder && holder.querySelector("[data-photo-preview]");
            var source = URL.createObjectURL(file);
            var image = new Image();
            image.onload = function () {
                var size = 480;
                var side = Math.min(image.naturalWidth, image.naturalHeight);
                var canvas = document.createElement("canvas");
                canvas.width = canvas.height = size;
                canvas.getContext("2d").drawImage(image, (image.naturalWidth - side) / 2, (image.naturalHeight - side) / 2,
                                                  side, side, 0, 0, size, size);
                URL.revokeObjectURL(source);
                canvas.toBlob(function (blob) {
                    if (blob && window.DataTransfer) {
                        var transfer = new DataTransfer();
                        transfer.items.add(new File([blob], "photo.jpg", { type: "image/jpeg" }));
                        input.files = transfer.files;
                        if (preview) {
                            preview.src = URL.createObjectURL(blob);
                        }
                    }
                    if (holder) {
                        holder.classList.add("is-uploading");
                    }
                    form.submit();
                }, "image/jpeg", 0.86);
            };
            image.onerror = function () {
                URL.revokeObjectURL(source);
                form.submit();
            };
            image.src = source;
        });
    });
    // Вільна клітинка сітки розкладу → форма «Поставити заняття» з цим днем і парою
    var addForm = document.getElementById("slot-form");
    if (addForm) {
        document.querySelectorAll("td.can-add").forEach(function (td) {
            td.tabIndex = 0;
            var pick = function () {
                ["day", "pair"].forEach(function (name) {
                    var select = addForm.elements[name];
                    var value = td.getAttribute("data-" + name);
                    if (select && select.value !== value) {
                        select.value = value;
                        select.dispatchEvent(new Event("change", { bubbles: true }));
                    }
                });
                addForm.scrollIntoView({ behavior: "smooth", block: "center" });
                addForm.classList.remove("is-picked");
                void addForm.offsetWidth;
                addForm.classList.add("is-picked");
                var first = addForm.querySelector(".combo-button, select[name=workloadId]");
                if (first) {
                    window.setTimeout(function () { first.focus({ preventScroll: true }); }, 450);
                }
            };
            td.addEventListener("click", function (e) {
                if (!e.target.closest(".lesson")) {
                    pick();
                }
            });
            td.addEventListener("keydown", function (e) {
                if ((e.key === "Enter" || e.key === " ") && e.target === td) {
                    e.preventDefault();
                    pick();
                }
            });
        });
    }

    // Друк тижня кнопкою в навігації: лише ця сітка (без журналу, профілю тощо)
    document.querySelectorAll("[data-print-scope] [data-print]").forEach(function (button) {
        button.addEventListener("click", function () {
            var scope = button.closest("[data-print-scope]");
            document.documentElement.classList.add("print-scope");
            scope.classList.add("is-print-target");
            var done = function () {
                document.documentElement.classList.remove("print-scope");
                scope.classList.remove("is-print-target");
                window.removeEventListener("afterprint", done);
            };
            window.addEventListener("afterprint", done);
        }, true);
    });
})();
