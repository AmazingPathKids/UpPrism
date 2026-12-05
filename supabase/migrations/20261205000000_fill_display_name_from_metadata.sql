-- FT-013: Sign in with Apple. Apple sends the parent's name only on the
-- first authorization and never puts it in the ID token, so when
-- handle_new_user() runs for a new Apple account raw_user_meta_data has
-- no full_name yet and profiles.display_name is created as ''. The app
-- then saves the name with auth.updateUser({data: {full_name}}) right
-- after sign-in, which only touches auth.users.
--
-- This trigger copies that full_name into profiles.display_name, but only
-- while display_name is still empty. A name the parent already has is
-- never overwritten, and since user metadata is writable by the user
-- themselves, this can't be used to change a name that's been set.
CREATE OR REPLACE FUNCTION public.fill_display_name_from_metadata()
RETURNS trigger AS $$
BEGIN
    UPDATE public.profiles
       SET display_name = btrim(NEW.raw_user_meta_data->>'full_name'),
           updated_at = now()
     WHERE user_id = NEW.id
       AND display_name = '';
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE TRIGGER on_auth_user_metadata_updated
    AFTER UPDATE OF raw_user_meta_data ON auth.users
    FOR EACH ROW
    WHEN (
        coalesce(btrim(NEW.raw_user_meta_data->>'full_name'), '') <> ''
        AND NEW.raw_user_meta_data->>'full_name'
            IS DISTINCT FROM OLD.raw_user_meta_data->>'full_name'
    )
    EXECUTE FUNCTION public.fill_display_name_from_metadata();
