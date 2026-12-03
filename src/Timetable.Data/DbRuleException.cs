using Npgsql;

namespace Timetable.Data;

/// <summary>
/// Порушення правила, перевіреного базою даних (CHECK, FK, UNIQUE, EXCLUDE, тригер),
/// з повідомленням для користувача і технічними деталями (SQLSTATE, ім'я обмеження).
/// </summary>
public sealed class DbRuleException : Exception
{
    public DbRuleException(string message, PostgresException inner)
        : base(message, inner)
    {
        SqlState = inner.SqlState;
        Constraint = inner.ConstraintName;
        Detail = inner.Detail;
        Hint = inner.Hint;
    }

    public string SqlState { get; }
    public string? Constraint { get; }
    public string? Detail { get; }
    public string? Hint { get; }

    public bool IsScheduleConflict => SqlState == PostgresErrorCodes.ExclusionViolation;

    /// <summary>Короткий технічний підпис: «23P01 · ex_slot_teacher».</summary>
    public string TechnicalCode => Constraint is null ? SqlState : $"{SqlState} · {Constraint}";
}

/// <summary>Переклад помилок PostgreSQL на зрозумілі повідомлення.</summary>
public static class DbErrorTranslator
{
    private static readonly Dictionary<string, string> ConstraintMessages = new(StringComparer.Ordinal)
    {
        ["ex_slot_teacher"] = "Викладач уже має заняття в цей час.",
        ["ex_slot_group"] = "У групи (підгрупи) вже є заняття в цей час.",
        ["ex_slot_classroom"] = "Аудиторія вже зайнята в цей час.",
        ["ck_person_name"] = "ПІБ — українськими літерами з великої літери; допускаються апостроф і дефіс.",
        ["ck_nonempty_text"] = "Поле не може бути порожнім або мати пробіли на початку чи в кінці.",
        ["ck_teacher_rate"] = "Ставка — від 0,25 до 1,5 з кроком 0,25.",
        ["ck_teacher_employment"] = "Дата звільнення не може бути раніше дати прийняття.",
        ["ck_classroom_room_no"] = "Номер аудиторії — 1–4 цифри, можливо з літерою (напр. 204а).",
        ["ck_classroom_capacity"] = "Місткість — від 1 до 300 місць.",
        ["ck_classroom_building"] = "Корпус — число від 1 до 9.",
        ["ck_group_students"] = "Кількість студентів — від 1 до 40.",
        ["ck_group_no"] = "Номер групи — від 1 до 9.",
        ["ck_discipline_short_name"] = "Скорочена назва — від 2 до 24 символів.",
        ["ck_subgroup_students"] = "Кількість студентів підгрупи має бути більшою за нуль.",
        ["uq_classroom"] = "Аудиторія з таким номером у цьому корпусі вже існує.",
        ["uq_discipline_name"] = "Дисципліна з такою назвою вже існує.",
        ["uq_study_group"] = "Група цієї спеціальності з таким роком набору й номером уже існує.",
        ["uq_workload"] = "Цей викладач уже закріплений за цим рядком плану (підгрупою).",
        ["fk_commission_head"] = "Викладач є головою циклової комісії: спершу призначте іншого голову.",
        ["fk_occurrence_slot"] = "Слот має історію занять у журналі (проведені, скасовані, заміни) — видалити його не можна.",
        ["fk_wa_subgroup"] = "Підгрупу використовує педнавантаження — спершу змініть розподіл.",
        ["uq_app_user_login"] = "Користувач із таким логіном уже існує.",
        ["uq_app_user_teacher"] = "Для цього викладача вже є обліковий запис.",
        ["ck_app_user_login"] = "Логін — 3–32 символи: латинські літери в нижньому регістрі, цифри, крапка, дефіс чи підкреслення; починається з літери.",
        ["ck_app_user_binding"] = "Для ролі «викладач» оберіть викладача, для ролі «студент» — групу; іншим ролям прив'язка не потрібна.",
        ["ck_occurrence_substitute"] = "Для статусу «заміна» оберіть викладача, який проведе заняття.",
        ["ck_email_address"] = "Пошта — у форматі ім'я@домен (латиницею, напр. ivanenko.o@college.edu.ua).",
        ["ck_phone_ua"] = "Телефон — український мобільний номер: +380 і 9 цифр (напр. +380 67 123 45 67).",
        ["uq_teacher_email"] = "Ця службова пошта вже належить іншому викладачеві.",
        ["uq_student_email"] = "Ця пошта вже належить іншому студентові.",
        ["ck_teacher_photo_size"] = "Фото має бути до 512 КБ.",
        ["ck_student_photo_size"] = "Фото має бути до 512 КБ.",
        ["ck_teacher_photo_type"] = "Фото — лише JPEG, PNG або WebP (вміст файлу має відповідати формату).",
        ["ck_student_photo_type"] = "Фото — лише JPEG, PNG або WebP (вміст файлу має відповідати формату).",
    };

    public static DbRuleException Translate(PostgresException e)
    {
        string message;
        if (e.SqlState.StartsWith("TT", StringComparison.Ordinal))
        {
            message = e.MessageText;                       // правила-тригери вже пишуть українською
        }
        else if (e.ConstraintName is { } name && ConstraintMessages.TryGetValue(name, out var known))
        {
            message = known;
        }
        else
        {
            message = e.SqlState switch
            {
                PostgresErrorCodes.ExclusionViolation => "Конфлікт: перетин із наявним записом.",
                PostgresErrorCodes.UniqueViolation => "Такий запис уже існує.",
                PostgresErrorCodes.ForeignKeyViolation when e.MessageText.Contains("update or delete")
                    => "Запис використовується в інших даних і не може бути видалений чи змінений.",
                PostgresErrorCodes.ForeignKeyViolation => "Посилання на запис, якого не існує.",
                PostgresErrorCodes.CheckViolation => "Значення порушує правило перевірки.",
                PostgresErrorCodes.NotNullViolation => $"Не заповнено обов'язкове поле ({e.ColumnName}).",
                PostgresErrorCodes.InsufficientPrivilege when e.MessageText.Contains("row-level security")
                    => "Змінювати можна лише власні заняття і лише на «проведено» або «скасовано» (політика RLS).",
                PostgresErrorCodes.InsufficientPrivilege => "Недостатньо прав у базі даних для цієї дії.",
                PostgresErrorCodes.StringDataRightTruncation => "Значення задовге.",
                PostgresErrorCodes.InvalidTextRepresentation or PostgresErrorCodes.InvalidDatetimeFormat
                    => "Неправильний формат значення.",
                _ => "Помилка бази даних: " + e.MessageText
            };
        }
        return new DbRuleException(message, e);
    }
}
