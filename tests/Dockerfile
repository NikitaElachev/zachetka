ARG APP_IMAGE
FROM ${APP_IMAGE}
COPY requirements.txt /tmp/test-requirements.txt
RUN pip install -r /tmp/test-requirements.txt
COPY . /app/tests
