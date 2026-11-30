export type Role = "admin" | "dean" | "teacher";
export type User = { login: string; role: Role };
export type Row = { id: number; [key: string]: any };

export async function api(path: string, method = "GET", data?: object) {
  const token = sessionStorage.getItem("session");
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  if (token) headers.Authorization = "Bearer " + token;
  const response = await fetch("/api/" + path, {
    method,
    headers,
    body: data === undefined ? undefined : JSON.stringify(data),
  });
  const result = await response.json();
  if (!response.ok) {
    if (response.status === 401 && path !== "login") {
      sessionStorage.removeItem("session");
      window.dispatchEvent(new Event("session-ended"));
    }
    throw new Error(result.detail || "Ошибка при обращении к серверу");
  }
  return result;
}

export const roles: Record<Role, string> = {
  admin: "Системный администратор",
  dean: "Сотрудник деканата",
  teacher: "Преподаватель",
};
export const forms = ["дневная", "вечерняя", "заочная"];
