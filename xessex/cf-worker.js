// Cloudflare Worker "gh-dispatch": the real clock of the scheduled workflows.
// Deployed by hand in the Cloudflare dashboard; this copy is for reference.
// Secret GITHUB_TOKEN: fine-grained token, Actions: Read and write on all target repositories.
// Cron Triggers in the Worker's settings must equal the keys of JOBS.
// The hourly check of the APK repository also gets the expiry date of that token (input
// worker_token_expires), so check.yml warns, and emails once a day, in the 14 days before it expires.
const OWNER = "gnadgnaoh";
const JOBS = {
  "23 * * * *":  [["revanced-magisk-module-private", "check.yml", { sendExpiry: true }]],
  "45 9 * * *":  [["revanced-magisk-module-private", "sync-upstream.yml"]],
  "5 */6 * * *": [
    ["morphe-patches-private", "check.yml"],
    ["Xray-core", "sync-upstream.yml", { ref: "huskydg/xhuskydg" }],
  ],
  "25 */6 * * *": [
    ["Magic_V2Ray", "sync-upstream.yml", { ref: "personal" }],
  ],
};

const headers = (env) => ({
  Accept: "application/vnd.github+json",
  Authorization: `Bearer ${env.GITHUB_TOKEN}`,
  "User-Agent": "cf-worker-dispatch",
  "X-GitHub-Api-Version": "2022-11-28",
});

// "2027-01-01 00:00:00 UTC", or "" for a token without expiry.
async function tokenExpiry(env) {
  try {
    const r = await fetch("https://api.github.com/rate_limit", { headers: headers(env) });
    return r.headers.get("github-authentication-token-expiration") || "";
  } catch {
    return "";
  }
}

async function dispatch(env, repo, wf, opts = {}) {
  const body = { ref: opts.ref || "main" };
  if (opts.sendExpiry) body.inputs = { worker_token_expires: await tokenExpiry(env) };
  const r = await fetch(
    `https://api.github.com/repos/${OWNER}/${repo}/actions/workflows/${wf}/dispatches`,
    { method: "POST", headers: headers(env), body: JSON.stringify(body) },
  );
  if (r.status !== 204) throw new Error(`${repo}/${wf}: ${r.status} ${await r.text()}`);
  console.log(`dispatched ${repo}/${wf} (${body.ref})`);
}

export default {
  async scheduled(event, env, ctx) {
    const jobs = JOBS[event.cron] || [];
    ctx.waitUntil(
      Promise.allSettled(jobs.map(([repo, wf, opts]) => dispatch(env, repo, wf, opts))).then((results) => {
        const errors = results.filter((r) => r.status === "rejected").map((r) => r.reason?.message || r.reason);
        if (errors.length) throw new Error(errors.join("; "));
      }),
    );
  },
};
