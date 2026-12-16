TEAM HUB v2 — setup guide (about 15 minutes, all free)
=====================================================

WHAT'S IN THIS FOLDER
- index.html           → the whole app (you deploy this to Netlify, like before)
- supabase-setup.sql   → creates the database, file storage and security rules
- README.txt           → this guide

WHAT'S NEW
- Real logins (Supabase). Passwords are encrypted. No secret key inside the page any more.
- File uploads that really work. Each person sees "My uploads"; project files are shared
  with that project's team; personal files are private (the owner can see them too).
- Project roles. Anyone can be LEAD on one project and MEMBER or VIEWER on another.
    Lead   → manages that project's tasks, members and meetings
    Member → moves their own tasks, uploads files
    Viewer → read only (good for interns)
- CRM tab (owner): clients, a sales pipeline (Lead → Contacted → Proposal → Won/Lost),
  and "Turn into project" for won deals. Cost and client details stay owner-only.
- Integrations: each person can connect their own GitHub, Claude and ChatGPT.
    GitHub  → see repos, commits and open pull requests; link a repo to a project
    Claude / ChatGPT → AI Assistant tab that knows your projects and tasks
- Live updates: changes show up for everyone without refreshing.
- Clock in/out history, activity log, meetings with real dates.


STEP 1 — Create a Supabase project
1. Go to https://supabase.com and sign up (free plan is fine).
2. Click "New project". Pick any name (e.g. teamhub), set a database password
   (save it somewhere), choose the region closest to you (e.g. Mumbai). Wait ~2 minutes.

STEP 2 — Create the database
1. In your Supabase project, open "SQL Editor" (left menu) → "New query".
2. Open supabase-setup.sql in Notepad, copy ALL of it, paste it in, click "Run".
3. You should see "Success. No rows returned".

STEP 3 — Login settings
1. Supabase → Authentication → Sign In / Providers → Email:
   turn OFF "Confirm email" (simplest for an internal team). Save.
   (If you leave it on, every new person must click a link in an email before signing in.)
2. Supabase → Authentication → URL Configuration:
   set Site URL to  https://tarondash.netlify.app   and add the same under Redirect URLs.
   (This makes "Forgot password" emails open your site.)

STEP 4 — Put your keys in index.html
1. Supabase → Project Settings → API (or "Data API" / "API Keys").
2. Copy the "Project URL" and the "anon public" key
   (newer projects may call it the "publishable" key — use that one).
   NEVER use the "service_role" / "secret" key in the page.
3. Open index.html in Notepad, find this near the top of the <script>:
      const CONFIG = {
        SUPABASE_URL: "",
        SUPABASE_ANON_KEY: ""
      };
   Paste the two values between the quotes. Save.
   (The anon key is meant to be public. The security rules from step 2 protect your data.)

STEP 5 — Deploy to Netlify (same as before)
1. app.netlify.com → your site "tarondash" → "Deploys".
2. Drag the folder (or just index.html) into the drop box. Wait ~10 seconds.

STEP 6 — Create the owner account RIGHT AWAY
1. Open tarondash.netlify.app. You'll see "Create the owner account".
2. Enter your name, email and a password. The FIRST account ever created becomes the owner,
   so do this immediately after deploying.

STEP 7 — Add your team
1. Team tab → "+ Add person" for Rohit, Sakshi, Vivek, Aditi, Tejas (Developer),
   interns (Intern).
   - Fill a password → the login is created now; share email + password with them.
   - Leave password empty → they open the site, click
     "Added by the owner? Create your account", and choose their own password.
   Only people you added can create an account.
2. Projects tab → "+ New project" (or CRM → won deal → "Turn into project").
   Open the project → add people with a project role (lead / member / viewer).
3. Disable someone who leaves: Team → "Disable". They lose access instantly.

STEP 8 (optional) — Bring over your old data
1. First add your team (step 7), so names can be matched.
2. Settings → "Import from the old Team Hub" → paste your old bin ID and Master Key
   (they are in the old index.html, in the CFG block). Click Import ONCE.
3. Old "files" were only names (the old app never stored the files), so re-upload them.
4. Then go to jsonbin.io and regenerate/delete that Master Key — it was visible to anyone
   who opened the old page's source.

CONNECTING TOOLS (each person does this for themselves, Integrations tab)
- GitHub: create a fine-grained token at github.com → Settings → Developer settings →
  Fine-grained tokens. Give it access to your repos with READ-ONLY Contents, Metadata and
  Pull requests. Paste it in Team Hub. To show a repo inside a project, Edit project →
  "GitHub repository" → e.g. your-org/your-repo.
- Claude: create an API key at console.anthropic.com → API keys (needs credits there).
  The default model is Claude Opus 5.5; you can switch to a cheaper model (Sonnet/Haiku)
  in the dropdown on the Integrations tab.
- ChatGPT: create an API key at platform.openai.com → API keys (needs API credits —
  a ChatGPT Plus subscription does NOT include API usage). Pick the model in the dropdown.
- Keys are stored in each person's private database row. Nobody else (not even the owner)
  can read them. AI usage is billed to the person whose key it is.

GOOD TO KNOW
- Free Supabase plan: 1 GB file storage, 500 MB database, plenty for a small team.
  Max 50 MB per file (change file_size_limit in supabase-setup.sql if needed).
  Free projects pause after 1 week with no visits; just open the Supabase dashboard
  and click "Restore" if that happens.
- Testing without editing index.html: if CONFIG is empty, the site asks for the URL and key
  and remembers them in that browser only. Fine for trying it; put them in the file for the team.
- If you change supabase-setup.sql later, you can run it again; it won't delete data.
