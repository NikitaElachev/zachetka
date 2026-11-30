import React, { useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import { api, roles, User } from "./api";
import { catalogs } from "./catalog";
import { Editor } from "./Editor";
import { Journal } from "./Journal";
import { Audit, Report } from "./Reports";
import "./style.css";

function App() {
  const [user, setUser] = useState<User | null>(null);
  const [page, setPage] = useState("home");
  const [error, setError] = useState("");
  useEffect(() => {
    function ended() {
      setUser(null);
      setPage("home");
    }
    window.addEventListener("session-ended", ended);
    if (sessionStorage.getItem("session"))
      api("me")
        .then(setUser)
        .catch((e) => setError(e.message));
    return () => window.removeEventListener("session-ended", ended);
  }, []);
  async function login(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setError("");
    const data = new FormData(e.currentTarget);
    try {
      const session = await api("login", "POST", Object.fromEntries(data));
      sessionStorage.setItem("session", session.token);
      setUser(session);
      setPage("home");
    } catch (e) {
      setError((e as Error).message);
    }
  }
  async function logout() {
    try {
      await api("logout", "POST");
      sessionStorage.removeItem("session");
      setUser(null);
      setPage("home");
    } catch (e) {
      setError((e as Error).message);
    }
  }
  if (!user)
    return (
      <main className="login">
        <h1>Зачётка</h1>
        <form onSubmit={login}>
          <h2>Вход в систему</h2>
          <label>
            Логин
            <input name="login" autoComplete="username" required />
          </label>
          <label>
            Пароль
            <input
              name="password"
              type="password"
              autoComplete="current-password"
              required
            />
          </label>
          {error && <p role="alert">{error}</p>}
          <button>Войти</button>
        </form>
      </main>
    );
  const sections: Record<string, string> = {
    home: "Главная",
    statistics: "Статистика",
    report: "Дисциплины",
  };
  if (user.role === "dean") {
    for (const name of [
      "specialties",
      "groups",
      "subjects",
      "plans",
      "students",
    ])
      sections[name] = catalogs[name].title;
  }
  if (user.role !== "admin") sections.journal = "Журнал успеваемости";
  if (user.role === "admin") {
    sections.accounts = "Учётные записи";
    sections.audit = "Журнал аудита";
  }
  return (
    <>
      <header>
        <strong>Зачётка</strong>
        <span>
          {user.login} · {roles[user.role]}
        </span>
        <button onClick={logout}>Выйти</button>
      </header>
      <div className="layout">
        <nav>
          {Object.entries(sections).map(([key, title]) => (
            <button
              key={key}
              aria-current={page === key ? "page" : undefined}
              onClick={() => setPage(key)}
            >
              {title}
            </button>
          ))}
        </nav>
        <main>
          <h1>{sections[page]}</h1>
          {error && <p role="alert">{error}</p>}
          {page === "home" && (
            <div className="home">
              {Object.entries(sections)
                .filter(([key]) => key !== "home")
                .map(([key, title]) => (
                  <button key={key} onClick={() => setPage(key)}>
                    {title}
                  </button>
                ))}
            </div>
          )}
          {catalogs[page] && <Editor key={page} section={page} />}
          {(page === "statistics" || page === "report") && (
            <Report key={page} statistics={page === "statistics"} />
          )}
          {page === "journal" && <Journal />}
          {page === "audit" && <Audit />}
        </main>
      </div>
    </>
  );
}
createRoot(document.getElementById("root")!).render(<App />);
