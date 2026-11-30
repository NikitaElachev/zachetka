import { forms, roles } from "./api";

export type Field = {
  key: string;
  label: string;
  type?: "number" | "password" | "checkbox";
  source?: string;
  options?: Record<string, string>;
  min?: number;
  max?: number;
  pattern?: string;
  optional?: boolean;
};
export const catalogs: Record<string, { title: string; fields: Field[] }> = {
  specialties: {
    title: "Специальности",
    fields: [
      {
        key: "code",
        label: "Шифр (00.00.00)",
        pattern: "[0-9]{2}[.][0-9]{2}[.][0-9]{2}",
      },
      { key: "name", label: "Название" },
    ],
  },
  groups: {
    title: "Группы",
    fields: [
      { key: "name", label: "Название" },
      { key: "specialty_id", label: "Специальность", source: "specialties" },
    ],
  },
  subjects: {
    title: "Справочник дисциплин",
    fields: [{ key: "name", label: "Название" }],
  },
  students: {
    title: "Студенты",
    fields: [
      { key: "surname", label: "Фамилия" },
      { key: "first_name", label: "Имя" },
      { key: "patronymic", label: "Отчество", optional: true },
      {
        key: "entry_year",
        label: "Год поступления",
        type: "number",
        min: 2016,
        max: new Date().getFullYear(),
      },
      {
        key: "study_form",
        label: "Форма обучения",
        options: Object.fromEntries(forms.map((form) => [form, form])),
      },
      { key: "group_id", label: "Группа", source: "groups" },
    ],
  },
  plans: {
    title: "Учебные планы",
    fields: [
      { key: "specialty_id", label: "Специальность", source: "specialties" },
      { key: "discipline_id", label: "Дисциплина", source: "subjects" },
      { key: "semester", label: "Семестр", type: "number", min: 1, max: 12 },
      { key: "hours", label: "Часы", type: "number", min: 1, max: 1000 },
      {
        key: "assessment",
        label: "Форма отчётности",
        options: { экзамен: "экзамен", зачет: "зачет" },
      },
    ],
  },
  accounts: {
    title: "Учётные записи",
    fields: [
      { key: "login", label: "Логин" },
      { key: "role", label: "Роль", options: roles },
      { key: "password", label: "Пароль", type: "password" },
      { key: "active", label: "Активна", type: "checkbox" },
    ],
  },
};
