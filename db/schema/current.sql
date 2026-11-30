--
-- PostgreSQL database dump
--

\restrict 6wBojkSIF1Jtd1Z6dRnaHfDnxAZz2HSSDapebWRT3NNNfoWf0tDBl0kp64gLwHt

-- Dumped from database version 18.6 (Debian 18.6-1.pgdg13+2)
-- Dumped by pg_dump version 18.6 (Debian 18.6-1.pgdg13+2)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: book; Type: SCHEMA; Schema: -; Owner: zachetka
--

CREATE SCHEMA book;


ALTER SCHEMA book OWNER TO zachetka;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.account (
    id integer NOT NULL,
    login text NOT NULL,
    password_hash text NOT NULL,
    role text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    failures integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone,
    CONSTRAINT account_login_check CHECK ((btrim(login) <> ''::text)),
    CONSTRAINT account_role_check CHECK ((role = ANY (ARRAY['admin'::text, 'dean'::text, 'teacher'::text])))
);


ALTER TABLE public.account OWNER TO zachetka;

--
-- Name: account_for_login(text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.account_for_login(username text) RETURNS SETOF public.account
    LANGUAGE sql
    AS $$
    select * from account where login = username for update;
$$;


ALTER FUNCTION book.account_for_login(username text) OWNER TO zachetka;

--
-- Name: accounts(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.accounts() RETURNS TABLE(id integer, login text, role text, active boolean)
    LANGUAGE sql STABLE
    AS $$
    select a.id, a.login, a.role, a.active from account a order by a.login;
$$;


ALTER FUNCTION book.accounts() OWNER TO zachetka;

--
-- Name: audit_change(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.audit_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare prior jsonb; actual jsonb;
begin
    prior := to_jsonb(old) - array['password_hash','locked_until','failures'];
    actual := to_jsonb(new) - array['password_hash','locked_until','failures'];
    if tg_table_name = 'account' and tg_op = 'UPDATE' and prior = actual
       and to_jsonb(old)->>'password_hash' = to_jsonb(new)->>'password_hash' then return new; end if;
    call book.log_event(coalesce(current_setting('book.actor',true),'Система'), tg_op, tg_table_name, prior, actual);
    return new;
end;
$$;


ALTER FUNCTION book.audit_change() OWNER TO zachetka;

--
-- Name: audit; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.audit (
    id bigint NOT NULL,
    created timestamp with time zone DEFAULT now() NOT NULL,
    actor text NOT NULL,
    action text NOT NULL,
    entity text NOT NULL,
    previous jsonb,
    current_value jsonb
);


ALTER TABLE public.audit OWNER TO zachetka;

--
-- Name: audit_page(bigint); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.audit_page(before_id bigint) RETURNS SETOF public.audit
    LANGUAGE sql STABLE
    AS $$
    select * from audit where before_id is null or id < before_id order by id desc limit 100;
$$;


ALTER FUNCTION book.audit_page(before_id bigint) OWNER TO zachetka;

--
-- Name: check_grade(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.check_grade() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    student_specialty integer;
    admission_year integer;
    plan curriculum%rowtype;
begin
    select g.specialty_id, s.entry_year into student_specialty, admission_year
    from student s join study_group g on g.id = s.group_id where s.id = new.student_id;
    select * into plan from curriculum where id = new.curriculum_id;
    if student_specialty <> plan.specialty_id then
        raise exception using errcode='P0422', message='Дисциплина отсутствует в плане специальности студента';
    end if;
    if new.academic_year < admission_year or new.academic_year > extract(year from current_date) then
        raise exception using errcode='P0422', message='Учебный год должен быть между годом поступления и текущим годом';
    end if;
    if plan.assessment = 'зачет' and new.grade not in ('зачтено','не зачтено') then
        raise exception using errcode='P0422', message='Для зачёта выберите «зачтено» или «не зачтено»';
    end if;
    if plan.assessment = 'экзамен' and new.grade not in ('отлично','хорошо','удовлетворительно','неудовлетворительно') then
        raise exception using errcode='P0422', message='Для экзамена выберите экзаменационную оценку';
    end if;
    return new;
end;
$$;


ALTER FUNCTION book.check_grade() OWNER TO zachetka;

--
-- Name: count_students(text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.count_students(form text) RETURNS bigint
    LANGUAGE sql STABLE
    AS $$
    select count(*) from student where study_form=form;
$$;


ALTER FUNCTION book.count_students(form text) OWNER TO zachetka;

--
-- Name: discipline_report(text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.discipline_report(search text) RETURNS TABLE(discipline text, specialty text, semester integer, hours integer, assessment text)
    LANGUAGE sql STABLE
    AS $$
    select d.name, s.code || ' · ' || s.name, p.semester, p.hours, p.assessment
    from curriculum p join specialty s on s.id=p.specialty_id join discipline d on d.id=p.discipline_id
    where strpos(lower(d.name),lower(search)) > 0 order by d.name,s.code,p.semester;
$$;


ALTER FUNCTION book.discipline_report(search text) OWNER TO zachetka;

--
-- Name: end_session(text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.end_session(token_digest text) RETURNS void
    LANGUAGE sql
    AS $$
    delete from user_session where digest=token_digest;
$$;


ALTER FUNCTION book.end_session(token_digest text) OWNER TO zachetka;

--
-- Name: failed_login(integer); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.failed_login(account_key integer) RETURNS void
    LANGUAGE sql
    AS $$
    update account set failures=case when failures>=4 then 0 else failures+1 end,
        locked_until=case when failures>=4 then now()+interval '15 minutes' end where id=account_key;
$$;


ALTER FUNCTION book.failed_login(account_key integer) OWNER TO zachetka;

--
-- Name: grade_sheet(integer, integer, integer); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.grade_sheet(group_key integer, school_year integer, plan_key integer) RETURNS TABLE(student_id integer, student_name text, id integer, grade text)
    LANGUAGE sql STABLE
    AS $$
    select s.id, concat_ws(' ',s.surname,s.first_name,s.patronymic), j.id, j.grade
    from student s join study_group g on g.id=s.group_id
    join curriculum p on p.specialty_id=g.specialty_id and p.id=plan_key
    left join grade_journal j on j.student_id=s.id and j.curriculum_id=p.id and j.academic_year=school_year
    where s.group_id=group_key and s.entry_year<=school_year order by s.surname,s.first_name,s.id;
$$;


ALTER FUNCTION book.grade_sheet(group_key integer, school_year integer, plan_key integer) OWNER TO zachetka;

--
-- Name: curriculum; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.curriculum (
    id integer NOT NULL,
    specialty_id integer NOT NULL,
    discipline_id integer NOT NULL,
    semester integer NOT NULL,
    hours integer NOT NULL,
    assessment text NOT NULL,
    CONSTRAINT curriculum_assessment_check CHECK ((assessment = ANY (ARRAY['экзамен'::text, 'зачет'::text]))),
    CONSTRAINT curriculum_hours_check CHECK (((hours >= 1) AND (hours <= 1000))),
    CONSTRAINT curriculum_semester_check CHECK (((semester >= 1) AND (semester <= 12)))
);


ALTER TABLE public.curriculum OWNER TO zachetka;

--
-- Name: list_curriculum(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.list_curriculum() RETURNS SETOF public.curriculum
    LANGUAGE sql STABLE
    AS $$
    select * from curriculum;
$$;


ALTER FUNCTION book.list_curriculum() OWNER TO zachetka;

--
-- Name: discipline; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.discipline (
    name text NOT NULL,
    id integer NOT NULL
);


ALTER TABLE public.discipline OWNER TO zachetka;

--
-- Name: list_discipline(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.list_discipline() RETURNS SETOF public.discipline
    LANGUAGE sql STABLE
    AS $$
    select * from discipline;
$$;


ALTER FUNCTION book.list_discipline() OWNER TO zachetka;

--
-- Name: specialty; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.specialty (
    id integer NOT NULL,
    code text NOT NULL,
    name text NOT NULL,
    CONSTRAINT specialty_code_check CHECK ((code ~ '^[0-9]{2}\.[0-9]{2}\.[0-9]{2}$'::text)),
    CONSTRAINT specialty_name_check CHECK ((btrim(name) <> ''::text))
);


ALTER TABLE public.specialty OWNER TO zachetka;

--
-- Name: list_specialty(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.list_specialty() RETURNS SETOF public.specialty
    LANGUAGE sql STABLE
    AS $$
    select * from specialty;
$$;


ALTER FUNCTION book.list_specialty() OWNER TO zachetka;

--
-- Name: student; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.student (
    id integer NOT NULL,
    surname text NOT NULL,
    first_name text NOT NULL,
    patronymic text,
    entry_year integer NOT NULL,
    study_form text NOT NULL,
    group_id integer NOT NULL,
    CONSTRAINT student_entry_year_check CHECK (((entry_year >= 2016) AND ((entry_year)::numeric <= EXTRACT(year FROM CURRENT_DATE)))),
    CONSTRAINT student_first_name_check CHECK ((btrim(first_name) <> ''::text)),
    CONSTRAINT student_study_form_check CHECK ((study_form = ANY (ARRAY['дневная'::text, 'вечерняя'::text, 'заочная'::text]))),
    CONSTRAINT student_surname_check CHECK ((btrim(surname) <> ''::text))
);


ALTER TABLE public.student OWNER TO zachetka;

--
-- Name: list_student(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.list_student() RETURNS SETOF public.student
    LANGUAGE sql STABLE
    AS $$
    select * from student;
$$;


ALTER FUNCTION book.list_student() OWNER TO zachetka;

--
-- Name: study_group; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.study_group (
    id integer NOT NULL,
    name text NOT NULL,
    specialty_id integer NOT NULL,
    CONSTRAINT study_group_name_check CHECK ((btrim(name) <> ''::text))
);


ALTER TABLE public.study_group OWNER TO zachetka;

--
-- Name: list_study_group(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.list_study_group() RETURNS SETOF public.study_group
    LANGUAGE sql STABLE
    AS $$
    select * from study_group;
$$;


ALTER FUNCTION book.list_study_group() OWNER TO zachetka;

--
-- Name: log_event(text, text, text, jsonb, jsonb); Type: PROCEDURE; Schema: book; Owner: zachetka
--

CREATE PROCEDURE book.log_event(IN who text, IN what text, IN subject text, IN before_value jsonb, IN after_value jsonb)
    LANGUAGE sql
    AS $$
    insert into audit(actor, action, entity, previous, current_value)
    values(who, what, subject, before_value, after_value);
$$;


ALTER PROCEDURE book.log_event(IN who text, IN what text, IN subject text, IN before_value jsonb, IN after_value jsonb) OWNER TO zachetka;

--
-- Name: save_account(integer, text, text, text, boolean); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_account(record_id integer, username text, hashed text, new_role text, enabled boolean) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if record_id is null then
        insert into account(login,password_hash,role,active) values(username,hashed,new_role,enabled) returning id into saved_id;
    else
        update account set login=username,password_hash=coalesce(hashed,password_hash),role=new_role,active=enabled
        where id=record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Пользователь не найден'; end if;
        delete from user_session where account_id=record_id;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_account(record_id integer, username text, hashed text, new_role text, enabled boolean) OWNER TO zachetka;

--
-- Name: save_curriculum(integer, integer, integer, integer, integer, text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_curriculum(record_id integer, p_specialty_id integer, p_discipline_id integer, p_semester integer, p_hours integer, p_assessment text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if record_id is null then
        insert into curriculum (specialty_id, discipline_id, semester, hours, assessment)
        values (p_specialty_id, p_discipline_id, p_semester, p_hours, p_assessment) returning id into saved_id;
    else
        update curriculum set
            specialty_id = p_specialty_id,
            discipline_id = p_discipline_id,
            semester = p_semester,
            hours = p_hours,
            assessment = p_assessment
        where id = record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Запись не найдена'; end if;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_curriculum(record_id integer, p_specialty_id integer, p_discipline_id integer, p_semester integer, p_hours integer, p_assessment text) OWNER TO zachetka;

--
-- Name: save_discipline(integer, text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_discipline(record_id integer, p_name text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if record_id is null then
        insert into discipline (name)
        values (p_name) returning id into saved_id;
    else
        update discipline set
            name = p_name
        where id = record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Запись не найдена'; end if;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_discipline(record_id integer, p_name text) OWNER TO zachetka;

--
-- Name: save_grade_journal(integer, integer, integer, integer, text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_grade_journal(record_id integer, p_student_id integer, p_curriculum_id integer, p_academic_year integer, p_grade text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if record_id is null then
        insert into grade_journal (student_id, curriculum_id, academic_year, grade)
        values (p_student_id, p_curriculum_id, p_academic_year, p_grade) returning id into saved_id;
    else
        update grade_journal set
            student_id = p_student_id,
            curriculum_id = p_curriculum_id,
            academic_year = p_academic_year,
            grade = p_grade
        where id = record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Запись не найдена'; end if;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_grade_journal(record_id integer, p_student_id integer, p_curriculum_id integer, p_academic_year integer, p_grade text) OWNER TO zachetka;

--
-- Name: save_specialty(integer, text, text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_specialty(record_id integer, p_code text, p_name text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if record_id is null then
        insert into specialty (code, name)
        values (p_code, p_name) returning id into saved_id;
    else
        update specialty set
            code = p_code,
            name = p_name
        where id = record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Запись не найдена'; end if;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_specialty(record_id integer, p_code text, p_name text) OWNER TO zachetka;

--
-- Name: save_student(integer, text, text, text, integer, text, integer); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_student(record_id integer, p_surname text, p_first_name text, p_patronymic text, p_entry_year integer, p_study_form text, p_group_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if p_entry_year < 2016 or p_entry_year > extract(year from current_date) then
        raise exception using errcode='P0422', message='Год поступления должен быть между 2016 и текущим годом';
    end if;
    if record_id is null then
        insert into student (surname, first_name, patronymic, entry_year, study_form, group_id)
        values (p_surname, p_first_name, p_patronymic, p_entry_year, p_study_form, p_group_id) returning id into saved_id;
    else
        update student set
            surname = p_surname,
            first_name = p_first_name,
            patronymic = p_patronymic,
            entry_year = p_entry_year,
            study_form = p_study_form,
            group_id = p_group_id
        where id = record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Запись не найдена'; end if;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_student(record_id integer, p_surname text, p_first_name text, p_patronymic text, p_entry_year integer, p_study_form text, p_group_id integer) OWNER TO zachetka;

--
-- Name: save_study_group(integer, text, integer); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.save_study_group(record_id integer, p_name text, p_specialty_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare saved_id integer;
begin
    if record_id is null then
        insert into study_group (name, specialty_id)
        values (p_name, p_specialty_id) returning id into saved_id;
    else
        update study_group set
            name = p_name,
            specialty_id = p_specialty_id
        where id = record_id returning id into saved_id;
        if not found then raise exception using errcode='P0404', message='Запись не найдена'; end if;
    end if;
    return saved_id;
end;
$$;


ALTER FUNCTION book.save_study_group(record_id integer, p_name text, p_specialty_id integer) OWNER TO zachetka;

--
-- Name: session_user(text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book."session_user"(token_digest text) RETURNS TABLE(id integer, login text, role text)
    LANGUAGE sql STABLE
    AS $$
    select a.id, a.login, a.role from user_session s
    join account a on a.id = s.account_id
    where s.digest = token_digest and s.expires > now() and a.active;
$$;


ALTER FUNCTION book."session_user"(token_digest text) OWNER TO zachetka;

--
-- Name: start_session(integer, text); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.start_session(account_key integer, token_digest text) RETURNS void
    LANGUAGE plpgsql
    AS $$
begin
    update account set failures=0,locked_until=null where id=account_key;
    delete from user_session where expires<=now();
    insert into user_session values(token_digest,account_key,now()+interval '8 hours');
end;
$$;


ALTER FUNCTION book.start_session(account_key integer, token_digest text) OWNER TO zachetka;

--
-- Name: validate_grades(); Type: FUNCTION; Schema: book; Owner: zachetka
--

CREATE FUNCTION book.validate_grades() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if exists (
        select 1 from grade_journal j join student s on s.id=j.student_id
        join study_group g on g.id=s.group_id join curriculum p on p.id=j.curriculum_id
        where ((tg_table_name='student' and s.id=new.id) or (tg_table_name='study_group' and g.id=new.id) or (tg_table_name='curriculum' and p.id=new.id)) and (
            g.specialty_id <> p.specialty_id or j.academic_year < s.entry_year
            or j.academic_year > extract(year from current_date)
            or (p.assessment='зачет' and j.grade not in ('зачтено','не зачтено'))
            or (p.assessment='экзамен' and j.grade not in ('отлично','хорошо','удовлетворительно','неудовлетворительно'))
        )
    ) then raise exception using errcode='P0422',
        message='Проверьте соответствие оценки форме отчетности, специальность и учебный год'; end if;
    return new;
end;
$$;


ALTER FUNCTION book.validate_grades() OWNER TO zachetka;

--
-- Name: study_form_totals; Type: VIEW; Schema: book; Owner: zachetka
--

CREATE VIEW book.study_form_totals AS
 SELECT forms.study_form,
    count(s.id) AS students
   FROM (( VALUES ('дневная'::text), ('вечерняя'::text), ('заочная'::text)) forms(study_form)
     LEFT JOIN public.student s ON ((s.study_form = forms.study_form)))
  GROUP BY forms.study_form;


ALTER VIEW book.study_form_totals OWNER TO zachetka;

--
-- Name: account_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.account ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.account_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: audit_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.audit ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: curriculum_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.curriculum ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.curriculum_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: discipline_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.discipline ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.discipline_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: grade_journal; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.grade_journal (
    id integer NOT NULL,
    student_id integer NOT NULL,
    curriculum_id integer NOT NULL,
    academic_year integer NOT NULL,
    grade text NOT NULL
);


ALTER TABLE public.grade_journal OWNER TO zachetka;

--
-- Name: grade_journal_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.grade_journal ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.grade_journal_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);


ALTER TABLE public.schema_migrations OWNER TO zachetka;

--
-- Name: specialty_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.specialty ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.specialty_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: student_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.student ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.student_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: study_group_id_seq; Type: SEQUENCE; Schema: public; Owner: zachetka
--

ALTER TABLE public.study_group ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.study_group_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: user_session; Type: TABLE; Schema: public; Owner: zachetka
--

CREATE TABLE public.user_session (
    digest text NOT NULL,
    account_id integer NOT NULL,
    expires timestamp with time zone NOT NULL
);


ALTER TABLE public.user_session OWNER TO zachetka;

--
-- Name: account account_login_key; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.account
    ADD CONSTRAINT account_login_key UNIQUE (login);


--
-- Name: account account_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.account
    ADD CONSTRAINT account_pkey PRIMARY KEY (id);


--
-- Name: audit audit_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.audit
    ADD CONSTRAINT audit_pkey PRIMARY KEY (id);


--
-- Name: curriculum curriculum_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.curriculum
    ADD CONSTRAINT curriculum_pkey PRIMARY KEY (id);


--
-- Name: curriculum curriculum_specialty_id_discipline_id_semester_key; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.curriculum
    ADD CONSTRAINT curriculum_specialty_id_discipline_id_semester_key UNIQUE (specialty_id, discipline_id, semester);


--
-- Name: discipline discipline_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.discipline
    ADD CONSTRAINT discipline_pkey PRIMARY KEY (name);


--
-- Name: grade_journal grade_journal_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.grade_journal
    ADD CONSTRAINT grade_journal_pkey PRIMARY KEY (id);


--
-- Name: grade_journal grade_journal_student_id_curriculum_id_academic_year_key; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.grade_journal
    ADD CONSTRAINT grade_journal_student_id_curriculum_id_academic_year_key UNIQUE (student_id, curriculum_id, academic_year);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: specialty specialty_code_key; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.specialty
    ADD CONSTRAINT specialty_code_key UNIQUE (code);


--
-- Name: specialty specialty_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.specialty
    ADD CONSTRAINT specialty_pkey PRIMARY KEY (id);


--
-- Name: student student_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.student
    ADD CONSTRAINT student_pkey PRIMARY KEY (id);


--
-- Name: study_group study_group_name_key; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.study_group
    ADD CONSTRAINT study_group_name_key UNIQUE (name);


--
-- Name: study_group study_group_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.study_group
    ADD CONSTRAINT study_group_pkey PRIMARY KEY (id);


--
-- Name: user_session user_session_pkey; Type: CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.user_session
    ADD CONSTRAINT user_session_pkey PRIMARY KEY (digest);


--
-- Name: discipline_id_idx; Type: INDEX; Schema: public; Owner: zachetka
--

CREATE UNIQUE INDEX discipline_id_idx ON public.discipline USING btree (id);


--
-- Name: journal_plan_idx; Type: INDEX; Schema: public; Owner: zachetka
--

CREATE INDEX journal_plan_idx ON public.grade_journal USING btree (curriculum_id);


--
-- Name: plan_discipline_idx; Type: INDEX; Schema: public; Owner: zachetka
--

CREATE INDEX plan_discipline_idx ON public.curriculum USING btree (discipline_id);


--
-- Name: student_form_idx; Type: INDEX; Schema: public; Owner: zachetka
--

CREATE INDEX student_form_idx ON public.student USING btree (study_form);


--
-- Name: student_group_idx; Type: INDEX; Schema: public; Owner: zachetka
--

CREATE INDEX student_group_idx ON public.student USING btree (group_id);


--
-- Name: student_surname_first_name_idx; Type: INDEX; Schema: public; Owner: zachetka
--

CREATE INDEX student_surname_first_name_idx ON public.student USING btree (surname, first_name);


--
-- Name: account audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.account FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: curriculum audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.curriculum FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: discipline audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.discipline FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: grade_journal audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.grade_journal FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: specialty audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.specialty FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: student audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.student FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: study_group audit_change; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER audit_change AFTER INSERT OR UPDATE ON public.study_group FOR EACH ROW EXECUTE FUNCTION book.audit_change();


--
-- Name: curriculum validate_grades; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER validate_grades AFTER UPDATE ON public.curriculum FOR EACH ROW EXECUTE FUNCTION book.validate_grades();


--
-- Name: grade_journal validate_grades; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER validate_grades BEFORE INSERT OR UPDATE ON public.grade_journal FOR EACH ROW EXECUTE FUNCTION book.check_grade();


--
-- Name: student validate_grades; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER validate_grades AFTER UPDATE ON public.student FOR EACH ROW EXECUTE FUNCTION book.validate_grades();


--
-- Name: study_group validate_grades; Type: TRIGGER; Schema: public; Owner: zachetka
--

CREATE TRIGGER validate_grades AFTER UPDATE ON public.study_group FOR EACH ROW EXECUTE FUNCTION book.validate_grades();


--
-- Name: curriculum curriculum_discipline_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.curriculum
    ADD CONSTRAINT curriculum_discipline_id_fkey FOREIGN KEY (discipline_id) REFERENCES public.discipline(id);


--
-- Name: curriculum curriculum_specialty_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.curriculum
    ADD CONSTRAINT curriculum_specialty_id_fkey FOREIGN KEY (specialty_id) REFERENCES public.specialty(id);


--
-- Name: grade_journal grade_journal_curriculum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.grade_journal
    ADD CONSTRAINT grade_journal_curriculum_id_fkey FOREIGN KEY (curriculum_id) REFERENCES public.curriculum(id);


--
-- Name: grade_journal grade_journal_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.grade_journal
    ADD CONSTRAINT grade_journal_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.student(id);


--
-- Name: student student_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.student
    ADD CONSTRAINT student_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.study_group(id);


--
-- Name: study_group study_group_specialty_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.study_group
    ADD CONSTRAINT study_group_specialty_id_fkey FOREIGN KEY (specialty_id) REFERENCES public.specialty(id);


--
-- Name: user_session user_session_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: zachetka
--

ALTER TABLE ONLY public.user_session
    ADD CONSTRAINT user_session_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.account(id);


--
-- PostgreSQL database dump complete
--

\unrestrict 6wBojkSIF1Jtd1Z6dRnaHfDnxAZz2HSSDapebWRT3NNNfoWf0tDBl0kp64gLwHt

