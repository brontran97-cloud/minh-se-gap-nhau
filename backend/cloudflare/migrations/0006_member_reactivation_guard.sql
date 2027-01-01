-- Preserve the two-active-member invariant for reactivation paths too.
CREATE TRIGGER IF NOT EXISTS couple_members_max_two_on_activate
BEFORE UPDATE OF is_active ON couple_members
WHEN OLD.is_active = 0 AND NEW.is_active = 1
BEGIN
  SELECT CASE
    WHEN (
      SELECT COUNT(*)
      FROM couple_members
      WHERE couple_id = NEW.couple_id
        AND is_active = 1
        AND user_id <> OLD.user_id
    ) >= 2
    THEN RAISE(ABORT, 'couple_already_has_two_members')
  END;
END;
