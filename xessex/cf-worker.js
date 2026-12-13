// Cloudflare Worker "gh-dispatch": the real clock of the scheduled workflows.
// Deployed by hand in the Cloudflare dashboard; this copy is for reference.
// Secret GITHUB_TOKEN: fine-grained token, Actions: Read and write on both repositories.
// Cron Triggers in the Worker's settings must equal the keys of JOBS.
const OWNER = "gnadgnaoh";
const JOBS = {
  "23 * * * *":  [["revanced-magisk-module-private", "check.yml"]],
  "45 9 * * *":  [["revanced-magisk-module-private", "sync-upstream.yml"]],
  "5 */6 * * *": [["morphe-patches-private", "check.yml"]],
};

async function dispatch(env, repo, wf) {
  const r = await fetch(
    `https://api.github.com/repos/${OWNER}/${repo}/actions/workflows/${wf}/dispatches`,
    {
      method: "POST",
      headers: {
        Accept: "application/vnd.github+json",
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        "User-Agent": "cf-worker-dispatch",
        "X-GitHub-Api-Version": "2022-11-28",
      },
      body: JSON.stringify({ ref: "main" }),
    },
  );
  if (r.status !== 204) throw new Error(`${repo}/${wf}: ${r.status} ${await r.text()}`);
  console.log(`dispatched ${repo}/${wf}`);
}

export default {
  async scheduled(event, env, ctx) {
    const jobs = JOBS[event.cron] || [];
    ctx.waitUntil(Promise.all(jobs.map(([repo, wf]) => dispatch(env, repo, wf))));
  },
};
