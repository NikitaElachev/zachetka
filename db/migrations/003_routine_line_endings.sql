-- migrate:up
DO $migration$
DECLARE
    routine record;
BEGIN
    FOR routine IN
        SELECT pg_get_functiondef(p.oid) AS definition
        FROM pg_proc AS p
        JOIN pg_namespace AS n ON n.oid = p.pronamespace
        WHERE n.nspname = 'book' AND p.prokind IN ('f', 'p')
          AND position(chr(13) || chr(10) in p.prosrc) > 0
    LOOP
        EXECUTE replace(routine.definition, chr(13) || chr(10), chr(10));
    END LOOP;
END;
$migration$;
-- migrate:down
