-- migrate:up
CREATE OR REPLACE VIEW book.study_form_totals AS
SELECT forms.study_form, count(s.id) AS students
FROM (VALUES ('дневная'), ('вечерняя'), ('заочная')) AS forms(study_form)
LEFT JOIN public.student s ON s.study_form = forms.study_form
GROUP BY forms.study_form;
-- migrate:down
DROP VIEW book.study_form_totals;
