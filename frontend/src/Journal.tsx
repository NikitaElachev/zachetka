import React, { useEffect, useState } from "react";
import { api, Row } from "./api";

export function Journal() {
  const [groups, setGroups] = useState<Row[]>([]);
  const [plans, setPlans] = useState<Row[]>([]);
  const [subjects, setSubjects] = useState<Row[]>([]);
  const [group, setGroup] = useState("");
  const [plan, setPlan] = useState("");
  const [year, setYear] = useState(String(new Date().getFullYear()));
  const [sheet, setSheet] = useState<Row[]>([]);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [loaded, setLoaded] = useState(false);
  useEffect(() => {
    Promise.all([api("groups"), api("plans"), api("subjects")])
      .then(([g, p, s]) => {
        setGroups(g);
        setPlans(p);
        setSubjects(s);
      })
      .catch((e) => setError(e.message));
  }, []);
  const specialty = groups.find((g) => g.id === Number(group))?.specialty_id;
  const selected = plans.find((p) => p.id === Number(plan));
  const grades =
    selected?.assessment === "зачет"
      ? ["зачтено", "не зачтено"]
      : ["отлично", "хорошо", "удовлетворительно", "неудовлетворительно"];
  function clear() {
    setSheet([]);
    setLoaded(false);
    setError("");
  }
  async function load() {
    setSheet(
      await api(
        "grades?group_id=" +
          group +
          "&academic_year=" +
          year +
          "&curriculum_id=" +
          plan,
      ),
    );
    setLoaded(true);
  }
  async function run(action: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await action();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  }
  async function save(row: Row, grade: string) {
    if (
      !grade ||
      !window.confirm(
        "Сохранить оценку «" + grade + "» для " + row.student_name + "?",
      )
    )
      return;
    await run(async () => {
      await api(
        row.id ? "grades/" + row.id : "grades",
        row.id ? "PUT" : "POST",
        {
          student_id: row.student_id,
          curriculum_id: Number(plan),
          academic_year: Number(year),
          grade,
        },
      );
      await load();
    });
  }
  return (
    <>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          run(load);
        }}
      >
        <fieldset disabled={busy}>
          <div className="fields">
            <label>
              Группа
              <select
                required
                value={group}
                onChange={(e) => {
                  setGroup(e.target.value);
                  setPlan("");
                  clear();
                }}
              >
                <option value="">Выберите</option>
                {groups.map((g) => (
                  <option key={g.id} value={g.id}>
                    {g.name}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Год начала учебного года
              <input
                type="number"
                required
                min={2016}
                max={new Date().getFullYear()}
                value={year}
                onChange={(e) => {
                  setYear(e.target.value);
                  clear();
                }}
              />
            </label>
            <label>
              Дисциплина и семестр
              <select
                required
                value={plan}
                onChange={(e) => {
                  setPlan(e.target.value);
                  clear();
                }}
              >
                <option value="">Выберите</option>
                {plans
                  .filter((p) => p.specialty_id === specialty)
                  .map((p) => (
                    <option key={p.id} value={p.id}>
                      {subjects.find((s) => s.id === p.discipline_id)?.name} ·
                      семестр {p.semester} · {p.assessment}
                    </option>
                  ))}
              </select>
            </label>
          </div>
          <button>Открыть ведомость</button>
        </fieldset>
      </form>
      {error && <p role="alert">{error}</p>}
      {loaded && (
        <table>
          <thead>
            <tr>
              <th>Студент</th>
              <th>Оценка</th>
            </tr>
          </thead>
          <tbody>
            {sheet.map((r) => (
              <tr key={r.student_id}>
                <td>{r.student_name}</td>
                <td>
                  <select
                    aria-label={"Оценка — " + r.student_name}
                    disabled={busy}
                    value={r.grade || ""}
                    onChange={(e) => save(r, e.target.value)}
                  >
                    <option value="">Выставить оценку</option>
                    {grades.map((g) => (
                      <option key={g}>{g}</option>
                    ))}
                  </select>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      {loaded && !sheet.length && <p>В ведомости нет студентов</p>}
    </>
  );
}
