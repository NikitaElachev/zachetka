import pytest
from fastapi import HTTPException

from security import require_admin, require_dean, require_editor


@pytest.mark.parametrize(
    "permission, role",
    [
        (require_admin, "admin"),
        (require_dean, "dean"),
        (require_editor, "dean"),
        (require_editor, "teacher"),
    ],
)
def test_allowed_role(permission, role):
    user = {"role": role}
    assert permission(user) == user


@pytest.mark.parametrize(
    "permission, role",
    [
        (require_admin, "teacher"),
        (require_admin, "dean"),
        (require_dean, "admin"),
        (require_dean, "teacher"),
        (require_editor, "admin"),
    ],
)
def test_wrong_role(permission, role):
    with pytest.raises(HTTPException) as error:
        permission({"role": role})
    assert error.value.status_code == 403
