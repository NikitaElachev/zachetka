import psycopg
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field, SecretStr
from typing import Literal

from db import connect, mark_actor, event
from security import (
    current_user,
    require_admin,
    require_dean,
    require_editor,
    passwords,
)

router = APIRouter(prefix="/api")
StudyForm = Literal["дневная", "вечерняя", "заочная"]


class Record(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")


def save(sql, params, user, entity):
    try:
        with connect() as conn:
            # Последовательная запись защищает связанные планы, группы и оценки.
            conn.execute("SELECT pg_advisory_xact_lock(70102)")
            mark_actor(conn, user["login"])
            return conn.execute(sql, params).fetchone()
    except psycopg.Error as error:
        messages = {
            "23505": "Такая запись уже существует",
            "23503": "Связанная запись не найдена",
            "23514": "Значение не соответствует допустимому формату или диапазону",
        }
        message = messages.get(error.sqlstate)
        if error.sqlstate in ("P0404", "P0422"):
            message = error.diag.message_primary
        if not message:
            raise
        # Исходная транзакция уже отменена. Событие ошибки должно сохраниться.
        with connect() as conn:
            event(conn, user["login"], f"{error.sqlstate}: {message}", entity)
        status = 404 if error.sqlstate == "P0404" else 422
        raise HTTPException(status, message) from error


def read_rows(sql, params=()):
    with connect() as conn:
        return conn.execute(sql, params).fetchall()


class Specialty(Record):
    code: str = Field(min_length=1, max_length=200)
    name: str = Field(min_length=1, max_length=200)


def save_specialty(record_id, data, user):
    return save(
        "SELECT book.save_specialty(%s, %s, %s) AS id",
        (record_id, data.code, data.name),
        user,
        "specialty",
    )


@router.get("/specialties")
def list_specialty(user=Depends(current_user)):
    return read_rows("SELECT * FROM book.list_specialty() ORDER BY id")


@router.post("/specialties")
def add_specialty(data: Specialty, user=Depends(require_dean)):
    return save_specialty(None, data, user)


@router.put("/specialties/{record_id}")
def edit_specialty(record_id: int, data: Specialty, user=Depends(require_dean)):
    return save_specialty(record_id, data, user)


class StudyGroup(Record):
    name: str = Field(min_length=1, max_length=200)
    specialty_id: int


def save_study_group(record_id, data, user):
    return save(
        "SELECT book.save_study_group(%s, %s, %s) AS id",
        (record_id, data.name, data.specialty_id),
        user,
        "study_group",
    )


@router.get("/groups")
def list_study_group(user=Depends(current_user)):
    return read_rows("SELECT * FROM book.list_study_group() ORDER BY id")


@router.post("/groups")
def add_study_group(data: StudyGroup, user=Depends(require_dean)):
    return save_study_group(None, data, user)


@router.put("/groups/{record_id}")
def edit_study_group(record_id: int, data: StudyGroup, user=Depends(require_dean)):
    return save_study_group(record_id, data, user)


class Discipline(Record):
    name: str = Field(min_length=1, max_length=200)


def save_discipline(record_id, data, user):
    return save(
        "SELECT book.save_discipline(%s, %s) AS id",
        (record_id, data.name),
        user,
        "discipline",
    )


@router.get("/subjects")
def list_discipline(user=Depends(current_user)):
    return read_rows("SELECT * FROM book.list_discipline() ORDER BY id")


@router.post("/subjects")
def add_discipline(data: Discipline, user=Depends(require_dean)):
    return save_discipline(None, data, user)


@router.put("/subjects/{record_id}")
def edit_discipline(record_id: int, data: Discipline, user=Depends(require_dean)):
    return save_discipline(record_id, data, user)


class Student(Record):
    surname: str = Field(min_length=1, max_length=200)
    first_name: str = Field(min_length=1, max_length=200)
    patronymic: str = Field(default="", max_length=200)
    entry_year: int
    study_form: StudyForm
    group_id: int


def save_student(record_id, data, user):
    return save(
        "SELECT book.save_student(%s, %s, %s, %s, %s, %s, %s) AS id",
        (
            record_id,
            data.surname,
            data.first_name,
            data.patronymic,
            data.entry_year,
            data.study_form,
            data.group_id,
        ),
        user,
        "student",
    )


@router.get("/students")
def list_student(user=Depends(require_dean)):
    return read_rows("SELECT * FROM book.list_student() ORDER BY id")


@router.post("/students")
def add_student(data: Student, user=Depends(require_dean)):
    return save_student(None, data, user)


@router.put("/students/{record_id}")
def edit_student(record_id: int, data: Student, user=Depends(require_dean)):
    return save_student(record_id, data, user)


class Curriculum(Record):
    specialty_id: int
    discipline_id: int
    semester: int
    hours: int
    assessment: str = Field(min_length=1, max_length=200)


def save_curriculum(record_id, data, user):
    return save(
        "SELECT book.save_curriculum(%s, %s, %s, %s, %s, %s) AS id",
        (
            record_id,
            data.specialty_id,
            data.discipline_id,
            data.semester,
            data.hours,
            data.assessment,
        ),
        user,
        "curriculum",
    )


@router.get("/plans")
def list_curriculum(user=Depends(current_user)):
    return read_rows(
        "SELECT * FROM book.list_curriculum() ORDER BY specialty_id, semester, id"
    )


@router.post("/plans")
def add_curriculum(data: Curriculum, user=Depends(require_dean)):
    return save_curriculum(None, data, user)


@router.put("/plans/{record_id}")
def edit_curriculum(record_id: int, data: Curriculum, user=Depends(require_dean)):
    return save_curriculum(record_id, data, user)


class GradeJournal(Record):
    student_id: int
    curriculum_id: int
    academic_year: int
    grade: str = Field(min_length=1, max_length=200)


def save_grade_journal(record_id, data, user):
    return save(
        "SELECT book.save_grade_journal(%s, %s, %s, %s, %s) AS id",
        (
            record_id,
            data.student_id,
            data.curriculum_id,
            data.academic_year,
            data.grade,
        ),
        user,
        "grade_journal",
    )


@router.post("/grades")
def add_grade_journal(data: GradeJournal, user=Depends(require_editor)):
    return save_grade_journal(None, data, user)


@router.put("/grades/{record_id}")
def edit_grade_journal(
    record_id: int, data: GradeJournal, user=Depends(require_editor)
):
    return save_grade_journal(record_id, data, user)


@router.get("/grades")
def list_grades(
    group_id: int, academic_year: int, curriculum_id: int, user=Depends(require_editor)
):
    return read_rows(
        "SELECT * FROM book.grade_sheet(%s,%s,%s)",
        (group_id, academic_year, curriculum_id),
    )


@router.get("/statistics")
def statistics(form: StudyForm, user=Depends(current_user)):
    with connect() as conn:
        return conn.execute(
            "SELECT book.count_students(%s) AS count", [form]
        ).fetchone()


@router.get("/discipline-report")
def report(search: str, user=Depends(current_user)):
    return read_rows("SELECT * FROM book.discipline_report(%s)", [search])


class Account(Record):
    login: str = Field(min_length=1, max_length=100)
    role: Literal["admin", "teacher", "dean"]
    active: bool = True
    password: SecretStr | None = None


def save_account(record_id, data, user):
    if record_id == user["id"] and (not data.active or data.role != "admin"):
        raise HTTPException(
            422, "Нельзя отключить свою административную учётную запись"
        )
    hashed = None
    if data.password and data.password.get_secret_value():
        hashed = passwords.hash(data.password.get_secret_value())
    if record_id is None and not hashed:
        raise HTTPException(422, "Введите пароль нового пользователя")
    return save(
        "SELECT book.save_account(%s,%s,%s,%s,%s) AS id",
        (record_id, data.login, hashed, data.role, data.active),
        user,
        "account",
    )


@router.get("/accounts")
def accounts(user=Depends(require_admin)):
    return read_rows("SELECT * FROM book.accounts()")


@router.post("/accounts")
def add_account(data: Account, user=Depends(require_admin)):
    return save_account(None, data, user)


@router.put("/accounts/{record_id}")
def edit_account(record_id: int, data: Account, user=Depends(require_admin)):
    return save_account(record_id, data, user)


@router.get("/audit")
def audit(before: int | None = None, user=Depends(require_admin)):
    return read_rows(
        "SELECT * FROM book.audit_page(%s)",
        [before],
    )


@router.get("/disciplines")
def discipline_names(user=Depends(current_user)):
    return [
        row["name"]
        for row in read_rows("SELECT name FROM book.list_discipline() ORDER BY name")
    ]


@router.get("/statistics/study-forms")
def study_form_totals(user=Depends(current_user)):
    return read_rows("SELECT * FROM book.study_form_totals ORDER BY study_form")


@router.get("/disciplines/count")
def discipline_count(user=Depends(current_user)):
    with connect() as conn:
        return conn.execute(
            "SELECT count(*) AS count FROM book.list_discipline()"
        ).fetchone()


@router.post("/disciplines")
def add_discipline_by_name(name: str, user=Depends(require_dean)):
    if not name.strip():
        raise HTTPException(422, "Введите название дисциплины")
    save_discipline(None, Discipline(name=name), user)
    return {"added": name}
