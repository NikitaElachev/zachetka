import secrets

import pytest
from fastapi.testclient import TestClient

from db import connect
from main import app, health
from security import passwords


def test_health():
    assert health() == {"status": "ok", "system": "Зачетка"}


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as browser:
        yield browser


@pytest.fixture
def school(client):
    suffix = secrets.token_hex(5)
    password = secrets.token_urlsafe(20)
    admin_login = "admin-" + suffix
    with connect() as conn:
        conn.execute(
            "SELECT book.save_account(NULL,%s,%s,'admin',true)",
            (admin_login, passwords.hash(password)),
        )

    def sign_in(login):
        response = client.post(
            "/api/login", json={"login": login, "password": password}
        )
        assert response.status_code == 200, response.text
        return {"Authorization": "Bearer " + response.json()["token"]}

    admin = sign_in(admin_login)
    users = {"admin": admin}
    for role in ["dean", "teacher"]:
        username = role + "-" + suffix
        data = {"login": username, "password": password, "role": role}
        assert client.post("/api/accounts", headers=admin, json=data).status_code == 200
        users[role] = sign_in(username)
    return users


def create(client, role, path, data):
    result = client.post("/api/" + path, headers=role, json=data)
    assert result.status_code == 200, result.text
    return result.json()["id"]


def test_access_and_sessions(client, school):
    assert client.get("/api/students").status_code == 401
    assert client.get("/api/audit", headers=school["teacher"]).status_code == 403
    assert client.get("/api/accounts", headers=school["dean"]).status_code == 403
    assert client.post("/api/logout", headers=school["teacher"]).status_code == 200
    assert client.get("/api/me", headers=school["teacher"]).status_code == 401


def test_gradebook_workflow(client, school):
    dean = school["dean"]
    teacher = school["teacher"]
    admin = school["admin"]
    specialty = create(
        client, dean, "specialties", {"code": "09.03.01", "name": "Информатика"}
    )
    second = create(
        client,
        dean,
        "specialties",
        {"code": "09.03.02", "name": "Информационные системы"},
    )
    group = create(client, dean, "groups", {"name": "241-А", "specialty_id": specialty})
    discipline = create(client, dean, "subjects", {"name": "Базы данных"})
    student = {
        "surname": "Тестов",
        "first_name": "Иван",
        "group_id": group,
        "entry_year": 2020,
        "study_form": "заочная",
    }
    assert (
        client.post("/api/students", headers=teacher, json=student).status_code == 403
    )
    assert (
        client.post(
            "/api/students", headers=dean, json={**student, "entry_year": 1800}
        ).status_code
        == 422
    )
    student_id = create(client, dean, "students", student)
    create(client, dean, "students", {**student, "first_name": "Анна"})
    for role in school.values():
        assert client.get(
            "/api/statistics", headers=role, params={"form": "заочная"}
        ).json() == {"count": 2}
        assert client.get(
            "/api/statistics", headers=role, params={"form": "вечерняя"}
        ).json() == {"count": 0}
    plan = {
        "specialty_id": specialty,
        "discipline_id": discipline,
        "semester": 2,
        "hours": 72,
        "assessment": "экзамен",
    }
    plan_id = create(client, dean, "plans", plan)
    assert client.post("/api/plans", headers=dean, json=plan).status_code == 422
    other = create(
        client,
        dean,
        "plans",
        {
            **plan,
            "specialty_id": second,
            "semester": 3,
            "hours": 36,
            "assessment": "зачет",
        },
    )
    report = client.get(
        "/api/discipline-report", headers=teacher, params={"search": "Базы"}
    ).json()
    assert [row["hours"] for row in report] == [72, 36]
    assert [row["assessment"] for row in report] == ["экзамен", "зачет"]
    grade = {
        "student_id": student_id,
        "curriculum_id": plan_id,
        "academic_year": 2022,
        "grade": "хорошо",
    }
    assert client.post("/api/grades", headers=admin, json=grade).status_code == 403
    for invalid in [
        {"grade": "зачтено"},
        {"curriculum_id": other},
        {"academic_year": 2019},
    ]:
        assert (
            client.post(
                "/api/grades", headers=teacher, json={**grade, **invalid}
            ).status_code
            == 422
        )
    record_id = create(client, dean, "grades", grade)
    changed = client.put(
        f"/api/grades/{record_id}", headers=teacher, json={**grade, "grade": "отлично"}
    )
    assert changed.status_code == 200
    sheet = client.get(
        "/api/grades",
        headers=teacher,
        params={"group_id": group, "curriculum_id": plan_id, "academic_year": 2022},
    ).json()
    assert len(sheet) == 2
    assert (
        next(row for row in sheet if row["student_id"] == student_id)["grade"]
        == "отлично"
    )
    audit = client.get("/api/audit", headers=admin).json()
    assert any(row["action"].startswith("P0422") for row in audit)
    edit = next(
        row
        for row in audit
        if row["action"] == "UPDATE" and row["entity"] == "grade_journal"
    )
    assert edit["previous"]["grade"] == "хорошо"
    assert edit["current_value"]["grade"] == "отлично"
    assert (
        client.put(
            f"/api/students/{student_id}",
            headers=dean,
            json={**student, "study_form": "дневная"},
        ).status_code
        == 200
    )
    assert (
        client.get("/api/statistics", headers=dean, params={"form": "дневная"}).json()[
            "count"
        ]
        == 1
    )
    assert (
        client.put(
            f"/api/groups/{group}",
            headers=dean,
            json={"name": "241-Б", "specialty_id": second},
        ).status_code
        == 422
    )
    for path, payload in [
        (f"groups/{group}", {"name": "241-Б", "specialty_id": specialty}),
        (f"subjects/{discipline}", {"name": "Системы баз данных"}),
        (f"specialties/{specialty}", {"code": "09.03.01", "name": "Информатика и ВТ"}),
        (f"plans/{plan_id}", {**plan, "hours": 100}),
    ]:
        assert client.put("/api/" + path, headers=dean, json=payload).status_code == 200


def test_account_lock_and_disable(client, school):
    admin = school["admin"]
    password = secrets.token_urlsafe(24)
    login = "blocked-" + secrets.token_hex(6)
    data = {"login": login, "password": password, "role": "teacher"}
    account_id = create(client, admin, "accounts", data)
    for attempt in range(5):
        assert (
            client.post(
                "/api/login", json={"login": login, "password": "ошибка"}
            ).status_code
            == 401
        )
    assert (
        client.post(
            "/api/login", json={"login": login, "password": password}
        ).status_code
        == 401
    )
    with connect() as conn:
        assert conn.execute(
            "SELECT locked_until > now() AS locked FROM account WHERE id=%s",
            [account_id],
        ).fetchone()["locked"]
    assert (
        client.put(
            f"/api/accounts/{account_id}", headers=admin, json={**data, "active": False}
        ).status_code
        == 200
    )


def test_legacy_discipline_survives_migration(client, school):
    subjects = client.get("/api/subjects", headers=school["dean"]).json()
    old_record = next(
        row for row in subjects if row["name"] == "Дисциплина из прежней версии"
    )
    assert old_record["id"] > 0


def test_expired_session(client, school):
    from security import digest

    token = school["dean"]["Authorization"].removeprefix("Bearer ")
    with connect() as conn:
        conn.execute(
            "UPDATE user_session SET expires = now() WHERE digest = %s",
            [digest(token)],
        )
    assert client.get("/api/me", headers=school["dean"]).status_code == 401
