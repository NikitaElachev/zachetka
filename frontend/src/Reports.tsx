import React, { useEffect, useState } from "react";
import { api, forms, Row } from "./api";

export function Report({ statistics }: { statistics: boolean }) {
  const [value, setValue] = useState(statistics ? forms[0] : "");
  const [count, setCount] = useState<number | null>(null);
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  async function search(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    setBusy(true);
    try {
      if (statistics)
        setCount(
          (await api("statistics?form=" + encodeURIComponent(value))).count,
        );
      else
        setRows(
          await api("discipline-report?search=" + encodeURIComponent(value)),
        );
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }
  return (
    <>
      <form onSubmit={search}>
        <fieldset disabled={busy}>
          <label>
            {statistics ? "Форма обучения" : "Название дисциплины"}
            {statistics ? (
              <select
                value={value}
                onChange={(e) => {
                  setValue(e.target.value);
                  setCount(null);
                }}
              >
                {forms.map((f) => (
                  <option key={f}>{f}</option>
                ))}
              </select>
            ) : (
              <input
                value={value}
                onChange={(e) => {
                  setValue(e.target.value);
                  setRows(null);
                }}
              />
            )}
          </label>
          <button>{statistics ? "Подсчитать" : "Найти"}</button>
        </fieldset>
      </form>
      {error && <p role="alert">{error}</p>}
      {count !== null && (
        <p>
          Количество студентов: <strong>{count}</strong>
        </p>
      )}
      {rows &&
        (rows.length ? (
          <table>
            <thead>
              <tr>
                {[
                  "Дисциплина",
                  "Специальность",
                  "Семестр",
                  "Часы",
                  "Форма отчётности",
                ].map((s) => (
                  <th key={s}>{s}</th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={[r.discipline, r.specialty, r.semester].join("/")}>
                  <td>{r.discipline}</td>
                  <td>{r.specialty}</td>
                  <td>{r.semester}</td>
                  <td>{r.hours}</td>
                  <td>{r.assessment}</td>
                </tr>
              ))}
            </tbody>
          </table>
        ) : (
          <p>Дисциплина в планах не найдена</p>
        ))}
    </>
  );
}

export function Audit() {
  const [rows, setRows] = useState<Row[]>([]);
  const [more, setMore] = useState(true);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  async function load(before?: number) {
    setBusy(true);
    try {
      const page = await api(before ? "audit?before=" + before : "audit");
      setRows((previous) => (before ? previous.concat(page) : page));
      setMore(page.length === 100);
      setError("");
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }
  useEffect(() => {
    load();
  }, []);
  return (
    <>
      {error && <p role="alert">{error}</p>}
      <table>
        <thead>
          <tr>
            <th>Время</th>
            <th>Пользователь</th>
            <th>Событие</th>
            <th>Объект</th>
            <th>Изменения</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id}>
              <td>{new Date(r.created).toLocaleString("ru-RU")}</td>
              <td>{r.actor}</td>
              <td>{r.action}</td>
              <td>{r.entity}</td>
              <td>
                {r.current_value && (
                  <details>
                    <summary>Посмотреть</summary>До:{" "}
                    {JSON.stringify(r.previous)}
                    <br />
                    После: {JSON.stringify(r.current_value)}
                  </details>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {more && rows.length > 0 && (
        <button disabled={busy} onClick={() => load(rows[rows.length - 1].id)}>
          Ещё записи
        </button>
      )}
    </>
  );
}
