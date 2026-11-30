-- migrate:up
CREATE INDEX student_surname_first_name_idx ON public.student (surname, first_name);
-- migrate:down
DROP INDEX public.student_surname_first_name_idx;
