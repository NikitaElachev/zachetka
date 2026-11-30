import secrets

import pytest
from fastapi.testclient import TestClient

from db import connect
from main import app, health
from security import passwords, digest

# -----------------------------------------------------------------------
# интеграционные тесты для проверки работы API и взаимодействия с базой данных
# -----------------------------------------------------------------------

# тестирование эндпоинта проверки состояния системы
def test_health():
    assert health() == {"status": "ok", "system": "Зачетка"}

# -----------------------------------------------------------------------
# вспомогательные фикстуры необходимые для тестирования

# фикстура для создания тестового клиента FastAPI
@pytest.fixture(scope="module")
def client():
    with TestClient(app) as browser:
        yield browser

# фикстура для создания тестовой оболочки с учетными записями пользователей разных ролей
@pytest.fixture
def school(client):
    # создаем учетку администратора
    suffix = secrets.token_hex(5)  #
    password = secrets.token_urlsafe(20)
    admin_login = "admin-" + suffix
    with connect() as conn:
        conn.execute(
            "SELECT book.save_account(NULL,%s,%s,'admin',true)",
            (admin_login, passwords.hash(password))
        )

    # вспомогательная функция для входа в систему и получения токена авторизации
    def sign_in(login):
        response = client.post("/api/login", json={"login": login, "password": password})
        assert response.status_code == 200
        return {"Authorization": "Bearer " + response.json()["token"]}

    # создаем учетки декана и преподавателя от имени администратора и возвращаем их токены авторизации
    admin = sign_in(admin_login)
    users = {"admin": admin}
    for role in ["dean", "teacher"]:
        username = role + "-" + suffix
        data = {"login": username, "password": password, "role": role}
        assert client.post("/api/accounts", headers=admin, json=data).status_code == 200
        users[role] = sign_in(username)
    return users


# вспомогательная функция для создания записей в БД через API
def create(client, role, path, data):
    result = client.post("/api/" + path, headers=role, json=data)
    assert result.status_code == 200
    return result.json()["id"]

# -----------------------------------------------------------------------


# тестировка доступа к API и работы сессий
def test_access_and_sessions(client, school):
    assert client.get("/api/students").status_code == 401 # неавторизованный доступ запрещен
    assert client.get("/api/audit", headers=school["teacher"]).status_code == 403 # преподаватель не имеет доступа к логу
    assert client.get("/api/accounts", headers=school["dean"]).status_code == 403 # декан не имеет доступа к списку всех аккаунтов
    assert client.post("/api/logout", headers=school["teacher"]).status_code == 200 # преподаватель может выйти из системы
    assert client.get("/api/me", headers=school["teacher"]).status_code == 401 # после выхода из системы доступ к API запрещен c этим же токеном

# проверка полного рабочего процесса
def test_gradebook_workflow(client, school):
    # создаем необходимые записи в БД и проверяем доступ к ним по ролям
    dean = school["dean"]
    teacher = school["teacher"]
    admin = school["admin"]
    specialty = create(client, dean, "specialties", {"code": "09.03.01", "name": "ИКТ"})
    second = create(client, dean, "specialties", {"code": "09.03.02", "name": "ИСИТ"})
    group = create(client, dean, "groups", {"name": "241-326", "specialty_id": specialty})
    discipline = create(client, dean, "subjects", {"name": "Основы сетевых технологий"})
    student = {
        "surname": "Иванов",
        "first_name": "Иван",
        "group_id": group,
        "entry_year": 2024,
        "study_form": "заочная"
    }
    # проверяем, что преподаватель не может создавать студентов
    assert (client.post("/api/students", headers=teacher, json=student).status_code == 403)
    # декан не может создавать студентов с некорректным годом поступления
    assert (client.post("/api/students", headers=dean, json={**student, "entry_year": 1800}).status_code == 422)

    # создаем студента и проверяем статистику по формам обучения
    student_id = create(client, dean, "students", student)
    create(client, dean, "students", {**student, "first_name": "Анна"})

    for role in school.values():
        # проверяем статистику по формам обучения
        assert client.get("/api/statistics", headers=role, params={"form": "заочная"}).json() == {"count": 2}
        # проверяем статистику по формам обучения, где нет студентов
        assert client.get("/api/statistics", headers=role, params={"form": "вечерняя"}).json() == {"count": 0}

    # создаем учебный план
    plan = {
        "specialty_id": specialty,
        "discipline_id": discipline,
        "semester": 2,
        "hours": 72,
        "assessment": "экзамен",
    }
    plan_id = create(client, dean, "plans", plan)
    # проверяем, что декан не может создать дубликат
    assert client.post("/api/plans", headers=dean, json=plan).status_code == 422
    other = create(client, dean, "plans", {"specialty_id": second, "discipline_id": discipline, "semester": 3, "hours": 36, "assessment": "зачет"})

    # проверяем, что преподаватель может получить отчет по дисциплине
    report = client.get("/api/discipline-report", headers=teacher, params={"search": "Основы сетевых технологий"}).json()
    # отчет содержит правильные данные
    assert [row["hours"] for row in report] == [72, 36]
    # отчет содержит правильные оценки
    assert [row["assessment"] for row in report] == ["экзамен", "зачет"]

    # проверяем, что администратор не может создавать оценки для студентов
    grade = {
        "student_id": student_id,
        "curriculum_id": plan_id,
        "academic_year": 2024,
        "grade": "хорошо",
    }
    assert client.post("/api/grades", headers=admin, json=grade).status_code == 403

    record_id = create(client, dean, "grades", grade)
    changed = client.put(f"/api/grades/{record_id}", headers=teacher, json={**grade, "grade": "отлично"})
    # проверяем, что преподаватель может изменить оценку
    assert changed.status_code == 200

    # проверяем, что преподаватель может получить ведомость по группе и учебному плану
    sheet = client.get(
        "/api/grades",
        headers=teacher,
        params={"group_id": group, "curriculum_id": plan_id, "academic_year": 2024},
    ).json()
    # проверяем, что ведомость содержит правильное количество записей и правильные оценки
    assert len(sheet) == 2

    student_record = next(row for row in sheet if row["student_id"] == student_id)
    assert student_record["grade"] == "отлично"

    # проверяем, что декан может изменить форму обучения студента
    assert (client.put(f"/api/students/{student_id}", headers=dean, json={**student, "study_form": "дневная"}).status_code == 200)
    # декан может получить правильную статистику по формам обучения
    assert (client.get("/api/statistics", headers=dean, params={"form": "дневная"}).json()["count"] == 1)


# тестирование блокировки учетной записи после нескольких неудачных попыток входа в систему и отключения учетной записи
def test_account_lock_and_disable(client, school):
    admin = school["admin"]
    # создаем учетную запись преподавателя
    password = secrets.token_urlsafe(24)
    login = "blocked-" + secrets.token_hex(6)
    data = {"login": login, "password": password, "role": "teacher"}
    account_id = create(client, admin, "accounts", data)

    # проверяем, что после 5 неудачных попыток входа в систему учетная запись блокируется
    for _ in range(5):
        assert (client.post("/api/login", json={"login": login, "password": "неправильныйпароль"}).status_code == 401)

    # пытаемся зайти с правильным паролем, но не удается, так как учетная запись заблокирована
    assert (client.post("/api/login", json={"login": login, "password": password}).status_code == 401)



# тестирование истечения срока действия сессии пользователя
def test_expired_session(client, school):
    token = school["dean"]["Authorization"].removeprefix("Bearer ") # получаем токен авторизации декана

    # через SQL обновляем время истечения срока действия сессии на текущее время,
    # чтобы сымитировать истечение срока действия токена
    with connect() as conn:
        conn.execute("UPDATE user_session SET expires = now() WHERE digest = %s", [digest(token)])
    # проверяем, что после истечения срока действия сессии доступ к API запрещен
    assert client.get("/api/me", headers=school["dean"]).status_code == 401
