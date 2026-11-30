from getpass import getpass

from db import connect, initialize, mark_actor
from security import passwords


def main():
    initialize()
    login = input("Логин первого администратора: ").strip()
    password = getpass("Пароль: ")
    if not login or not password:
        raise SystemExit("Введите логин и пароль")
    with connect() as conn:
        conn.execute("SELECT pg_advisory_xact_lock(70102)")
        if conn.execute("SELECT id FROM book.accounts() LIMIT 1").fetchone():
            raise SystemExit("Первый пользователь уже создан")
        mark_actor(conn, login)
        conn.execute(
            "SELECT book.save_account(NULL,%s,%s,'admin',true)",
            (login, passwords.hash(password)),
        )
    print("Администратор создан")


if __name__ == "__main__":
    main()
