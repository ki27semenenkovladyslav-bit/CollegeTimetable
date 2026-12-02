// CollegeTimetable — мінімум JavaScript: підтвердження дій і підбір вільних аудиторій.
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
})();
