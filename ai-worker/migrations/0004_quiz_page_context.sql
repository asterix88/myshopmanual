-- Better quiz drafts (Anas, 16 Dec 2026): each page of a "Buat draf kuis" job
-- keeps where it sits in the manual, sent to the writer and the curator.
ALTER TABLE quiz_job_page ADD COLUMN chapter TEXT;  -- the bookmark title the page sits under
ALTER TABLE quiz_job_page ADD COLUMN before_text TEXT;  -- the end of the page before it
