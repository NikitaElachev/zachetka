import React, { useEffect, useState } from "react";
import { api, Row } from "./api";
import { catalogs, Field } from "./catalog";

export function Editor({ section }: { section: string }) {
  const { fields } = catalogs[section];
  const [rows, setRows] = useState<Row[]>([]);
  const [lookups, setLookups] = useState<Record<string, Row[]>>({});
  const [draft, setDraft] = useState<Record<string, any> | null>(null);
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState("");
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const filterField = fields.find(
    (f) => f.key === "specialty_id" || f.key === "group_id",
  );
  async function load() {
    const lists: Record<string, Row[]> = {};
    for (const field of fields) {
      if (field.source) lists[field.source] = await api(field.source);
    }
    setLookups(lists);
    setRows(await api(section));
  }
  useEffect(() => {
    load().catch((e) => setError(e.message));
  }, [section]);
  function label(field: Field, value: any) {
    if (field.source) {
      const row = lookups[field.source]?.find((item) => item.id === value);
      return row?.code ? row.code + " · " + row.name : row?.name;
    }
    if (field.options) return field.options[value];
    if (field.type === "checkbox") return value ? "Да" : "Нет";
    return value;
  }
  function change(key: string, value: any) {
    setDraft({ ...draft, [key]: value });
  }
  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!draft) return;
    setSaving(true);
    setError("");
    const data: Record<string, any> = {};
    for (const field of fields) {
      if (field.type === "password" && !draft.password && draft.id) continue;
      data[field.key] = draft[field.key] ?? "";
    }
    try {
      await api(
        draft.id ? section + "/" + draft.id : section,
        draft.id ? "PUT" : "POST",
        data,
      );
      setDraft(null);
      await load();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setSaving(false);
    }
  }
  const visible = fields.filter((f) => f.type !== "password");
  const filtered = rows.filter((row) => {
    if (filter && filterField && row[filterField.key] !== Number(filter))
      return false;
    return visible.some((f) =>
      String(label(f, row[f.key]) ?? "")
        .toLowerCase()
        .includes(query.toLowerCase()),
    );
  });
  return (
    <>
      <div className="toolbar">
        <label>
          Поиск
          <input value={query} onChange={(e) => setQuery(e.target.value)} />
        </label>
        {filterField && (
          <label>
            {filterField.label}
            <select value={filter} onChange={(e) => setFilter(e.target.value)}>
              <option value="">Все</option>
              {lookups[filterField.source!]?.map((r) => (
                <option key={r.id} value={r.id}>
                  {r.name}
                </option>
              ))}
            </select>
          </label>
        )}
        <button
          onClick={() => {
            setDraft({ active: true });
            setError("");
          }}
        >
          Добавить
        </button>
      </div>
      {error && <p role="alert">{error}</p>}
      {draft && (
        <form onSubmit={submit}>
          <h2>{draft.id ? "Изменение записи" : "Новая запись"}</h2>
          <div className="fields">
            {fields.map((f) => (
              <label key={f.key}>
                {f.label}
                {f.source || f.options ? (
                  <select
                    aria-label={f.label}
                    required
                    value={draft[f.key] ?? ""}
                    onChange={(e) =>
                      change(
                        f.key,
                        f.source ? Number(e.target.value) : e.target.value,
                      )
                    }
                  >
                    <option value="">Выберите</option>
                    {f.source
                      ? lookups[f.source]?.map((r) => (
                          <option key={r.id} value={r.id}>
                            {label(f, r.id)}
                          </option>
                        ))
                      : Object.entries(f.options!).map(([value, text]) => (
                          <option key={value} value={value}>
                            {text}
                          </option>
                        ))}
                  </select>
                ) : f.type === "checkbox" ? (
                  <input
                    aria-label={f.label}
                    type="checkbox"
                    checked={!!draft[f.key]}
                    onChange={(e) => change(f.key, e.target.checked)}
                  />
                ) : (
                  <input
                    aria-label={f.label}
                    type={f.type || "text"}
                    min={f.min}
                    max={f.max}
                    pattern={f.pattern}
                    required={
                      !f.optional && !(draft.id && f.type === "password")
                    }
                    value={draft[f.key] ?? ""}
                    placeholder={
                      draft.id && f.type === "password"
                        ? "Оставьте пустым, чтобы сохранить пароль"
                        : ""
                    }
                    onChange={(e) => change(f.key, e.target.value)}
                  />
                )}
              </label>
            ))}
          </div>
          <button disabled={saving}>Сохранить</button>{" "}
          <button type="button" onClick={() => setDraft(null)}>
            Отмена
          </button>
        </form>
      )}
      <table>
        <thead>
          <tr>
            {visible.map((f) => (
              <th key={f.key}>{f.label}</th>
            ))}
            <th></th>
          </tr>
        </thead>
        <tbody>
          {filtered.map((row) => (
            <tr key={row.id}>
              {visible.map((f) => (
                <td key={f.key}>{label(f, row[f.key])}</td>
              ))}
              <td>
                <button
                  onClick={() => {
                    setDraft({ ...row });
                    setError("");
                  }}
                >
                  Изменить
                </button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {!filtered.length && <p>Записей нет</p>}
    </>
  );
}
