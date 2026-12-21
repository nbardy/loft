import { Container, getContainer, type StopParams } from "@cloudflare/containers";

export interface Env {
  TINKER_RUNNER: DurableObjectNamespace<TinkerRunnerContainer>;
  LOFT_TRAINING_DATA: R2Bucket;

  // Encrypted Worker secrets (declared in wrangler.jsonc `secrets.required`)
  RUNNER_AUTH_TOKEN: string;
  TINKER_API_KEY: string;
  R2_ACCOUNT_ID: string;
  R2_ACCESS_KEY_ID: string;
  R2_SECRET_ACCESS_KEY: string;

  // Non-secret vars
  R2_BUCKET: string;
  R2_DATASET_KEY: string;
  SYNC_INTERVAL_S?: string;
}

const CONTAINER_PORT = 8080;
const DEFAULT_RUNNER_ID = "primary";
const JOB_ID_RE = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/;
const RUNNER_ID_RE = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$/;
const ALLOWED_JOB_TYPES = new Set(["sft", "eval", "rl"]);

/**
 * Container-backed Durable Object that supervises long-running Tinker SFT, Eval,
 * and RL jobs. Secrets are injected at runtime via `envVars` (never baked into
 * the Docker image), and `onActivityExpired` keeps the container alive while any
 * training subprocess is actively running.
 */
export class TinkerRunnerContainer extends Container<Env> {
  defaultPort = CONTAINER_PORT;
  sleepAfter = "30m";
  enableInternet = true;
  pingEndpoint = "localhost/health";

  constructor(ctx: ConstructorParameters<typeof Container<Env>>[0], env: Env) {
    super(ctx, env);
    this.envVars = {
      TINKER_API_KEY: env.TINKER_API_KEY ?? "",
      R2_ACCOUNT_ID: env.R2_ACCOUNT_ID ?? "",
      R2_ACCESS_KEY_ID: env.R2_ACCESS_KEY_ID ?? "",
      R2_SECRET_ACCESS_KEY: env.R2_SECRET_ACCESS_KEY ?? "",
      R2_BUCKET: env.R2_BUCKET ?? "loft-training-data",
      R2_DATASET_KEY:
        env.R2_DATASET_KEY ?? "datasets/loft-traces-v1/prepared.jsonl.gz",
      SYNC_INTERVAL_S: env.SYNC_INTERVAL_S ?? "15",
    };
  }

  override onStart(): void {
    console.log(JSON.stringify({ event: "container_started", port: this.defaultPort }));
  }

  override onStop(params: StopParams): void {
    console.log(
      JSON.stringify({
        event: "container_stopped",
        exitCode: params.exitCode,
        reason: params.reason,
      }),
    );
  }

  override onError(error: unknown): void {
    console.error(
      JSON.stringify({
        event: "container_error",
        error: error instanceof Error ? error.message : String(error),
      }),
    );
  }

  /**
   * Prevent Cloudflare's inactivity timeout from killing an active detached
   * training run when no client HTTP requests have arrived for `sleepAfter`.
   * Once `active_jobs === 0`, the container stops cleanly so billing returns to $0.
   */
  override async onActivityExpired(): Promise<void> {
    if (!this.ctx.container?.running) {
      return;
    }

    try {
      const port = this.ctx.container.getTcpPort(CONTAINER_PORT);
      const res = await port.fetch("http://container/health", {
        signal: AbortSignal.timeout(3000),
      });
      if (res.ok) {
        const health = (await res.json()) as { active_jobs?: number };
        if (typeof health.active_jobs === "number" && health.active_jobs > 0) {
          console.log(
            JSON.stringify({
              event: "activity_renewed_active_jobs",
              activeJobs: health.active_jobs,
            }),
          );
          this.renewActivityTimeout();
          return;
        }
      }
    } catch (err) {
      console.warn(
        JSON.stringify({
          event: "activity_health_probe_failed",
          error: err instanceof Error ? err.message : String(err),
        }),
      );
    }

    await this.stop();
  }
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body, null, 2) + "\n", {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
    },
  });
}

async function sha256Bytes(value: string): Promise<Uint8Array> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return new Uint8Array(digest);
}

/** Constant-time bearer token check using fixed-length SHA-256 digests. */
async function isAuthorized(request: Request, expectedToken: string): Promise<boolean> {
  if (!expectedToken || expectedToken.length < 16) {
    return false;
  }
  const auth = request.headers.get("authorization") ?? "";
  if (!auth.startsWith("Bearer ")) {
    return false;
  }
  const presented = auth.slice("Bearer ".length).trim();
  if (!presented) {
    return false;
  }
  const [a, b] = await Promise.all([
    sha256Bytes(presented),
    sha256Bytes(expectedToken),
  ]);
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

function selectRunnerId(request: Request, url: URL): string | null {
  const raw =
    url.searchParams.get("runner") ??
    request.headers.get("x-runner-id") ??
    DEFAULT_RUNNER_ID;
  return RUNNER_ID_RE.test(raw) ? raw : null;
}

async function readR2Json(bucket: R2Bucket, key: string): Promise<unknown | null> {
  const obj = await bucket.get(key);
  if (!obj) {
    return null;
  }
  try {
    return await obj.json();
  } catch {
    return null;
  }
}

async function readJobStatusFromR2(
  bucket: R2Bucket,
  jobId: string,
): Promise<Record<string, unknown> | null> {
  const prefix = `runs/${jobId}`;
  const [runnerStatus, runnerMeta, state, summary, plan] = await Promise.all([
    readR2Json(bucket, `${prefix}/runner_status.json`),
    readR2Json(bucket, `${prefix}/runner_meta.json`),
    readR2Json(bucket, `${prefix}/state.json`),
    readR2Json(bucket, `${prefix}/summary.json`),
    readR2Json(bucket, `${prefix}/plan.json`),
  ]);

  if (!runnerStatus && !runnerMeta && !state && !summary && !plan) {
    return null;
  }

  return {
    job_id: jobId,
    source: "r2",
    r2_prefix: `${prefix}/`,
    runner_status: runnerStatus,
    runner_meta: runnerMeta,
    state,
    summary,
    has_plan: plan !== null,
  };
}

async function readJobEventsFromR2(
  bucket: R2Bucket,
  jobId: string,
  tail: number,
): Promise<Record<string, unknown> | null> {
  const candidates = [
    `runs/${jobId}/events.jsonl`,
    `runs/${jobId}/metrics.jsonl`,
    `runs/${jobId}/results.jsonl`,
  ];
  for (const key of candidates) {
    const obj = await bucket.get(key);
    if (!obj) {
      continue;
    }
    const text = await obj.text();
    const lines = text.split("\n").filter((ln) => ln.trim().length > 0);
    const sliced = lines.slice(-tail);
    const events = sliced.map((ln) => {
      try {
        return JSON.parse(ln);
      } catch {
        return { raw: ln };
      }
    });
    return {
      job_id: jobId,
      source: "r2",
      source_file: key,
      total_lines: lines.length,
      count: events.length,
      events,
    };
  }
  return null;
}

function forwardRequest(request: Request, targetPath: string, bodyText?: string): Request {
  const headers = new Headers();
  const contentType = request.headers.get("content-type");
  if (contentType) {
    headers.set("content-type", contentType);
  }
  return new Request(`http://container${targetPath}`, {
    method: request.method,
    headers,
    body: bodyText,
  });
}

function parseTailParam(url: URL): number {
  const raw = url.searchParams.get("tail");
  if (!raw) {
    return 100;
  }
  const n = Number.parseInt(raw, 10);
  if (!Number.isFinite(n) || n < 1) {
    return 100;
  }
  return Math.min(n, 2000);
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (!(await isAuthorized(request, env.RUNNER_AUTH_TOKEN))) {
      return jsonResponse({ error: "unauthorized" }, 401);
    }

    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";
    const runnerId = selectRunnerId(request, url);
    if (!runnerId) {
      return jsonResponse(
        { error: "invalid_runner_id", message: "Runner ID must match [a-zA-Z0-9._-]{1,64}" },
        400,
      );
    }

    const container = getContainer(env.TINKER_RUNNER, runnerId);

    // GET /health
    if (request.method === "GET" && path === "/health") {
      if (url.searchParams.get("container") === "false") {
        return jsonResponse({
          status: "ok",
          worker: "ok",
          runner_id: runnerId,
          r2_bucket: env.R2_BUCKET,
          container_checked: false,
        });
      }
      const res = await container.fetch(forwardRequest(request, "/health"));
      const containerBody = await res.json().catch(() => ({ raw_status: res.status }));
      return jsonResponse(
        {
          worker: "ok",
          runner_id: runnerId,
          r2_bucket: env.R2_BUCKET,
          container: containerBody,
        },
        res.status,
      );
    }

    // GET /jobs (list run prefixes recorded in private R2)
    if (request.method === "GET" && path === "/jobs") {
      const listed = await env.LOFT_TRAINING_DATA.list({
        prefix: "runs/",
        delimiter: "/",
        limit: 100,
      });
      const jobIds = (listed.delimitedPrefixes ?? []).map((p) =>
        p.replace(/^runs\//, "").replace(/\/$/, ""),
      );
      return jsonResponse({
        r2_bucket: env.R2_BUCKET,
        count: jobIds.length,
        jobs: jobIds,
      });
    }

    // POST /jobs/start
    if (request.method === "POST" && path === "/jobs/start") {
      let payload: Record<string, unknown>;
      try {
        payload = (await request.json()) as Record<string, unknown>;
      } catch {
        return jsonResponse({ error: "invalid_json" }, 400);
      }

      const jobType = String(payload.job_type ?? "sft");
      if (!ALLOWED_JOB_TYPES.has(jobType)) {
        return jsonResponse(
          { error: "invalid_job_type", allowed: Array.from(ALLOWED_JOB_TYPES) },
          400,
        );
      }

      const jobId =
        typeof payload.job_id === "string" && payload.job_id.trim().length > 0
          ? payload.job_id.trim()
          : `${jobType}-${new Date().toISOString().replace(/[:.]/g, "-")}`;
      if (!JOB_ID_RE.test(jobId)) {
        return jsonResponse(
          { error: "invalid_job_id", message: "job_id must match ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$" },
          400,
        );
      }

      const normalizedBody = JSON.stringify({ ...payload, job_id: jobId, job_type: jobType });
      const res = await container.fetch(
        forwardRequest(request, "/jobs/start", normalizedBody),
      );
      const data = await res.json().catch(() => ({ error: "upstream_non_json" }));

      if (res.ok) {
        await env.LOFT_TRAINING_DATA.put(
          `runs/${jobId}/runner_meta.json`,
          JSON.stringify(
            {
              job_id: jobId,
              job_type: jobType,
              runner_id: runnerId,
              subcommand: payload.subcommand ?? (jobType === "eval" ? "run" : "train"),
              resume: Boolean(payload.resume),
              dispatched_at: new Date().toISOString(),
            },
            null,
            2,
          ) + "\n",
          { httpMetadata: { contentType: "application/json" } },
        );
      }

      return jsonResponse(
        {
          runner_id: runnerId,
          ...(typeof data === "object" && data !== null ? data : { result: data }),
        },
        res.status,
      );
    }

    // Match /jobs/:id/(status|events|stop)
    const jobMatch = path.match(/^\/jobs\/([^/]+)\/(status|events|stop)$/);
    if (!jobMatch) {
      return jsonResponse({ error: "not_found", path }, 404);
    }

    const jobId = decodeURIComponent(jobMatch[1]);
    const action = jobMatch[2];
    if (!JOB_ID_RE.test(jobId)) {
      return jsonResponse({ error: "invalid_job_id" }, 400);
    }

    // GET /jobs/:id/status
    if (request.method === "GET" && action === "status") {
      if (url.searchParams.get("source") === "r2") {
        const r2Status = await readJobStatusFromR2(env.LOFT_TRAINING_DATA, jobId);
        if (!r2Status) {
          return jsonResponse({ error: "job_not_found", job_id: jobId }, 404);
        }
        return jsonResponse(r2Status, 200);
      }

      try {
        const res = await container.fetch(
          forwardRequest(request, `/jobs/${encodeURIComponent(jobId)}/status`),
        );
        if (res.ok) {
          const live = (await res.json()) as Record<string, unknown>;
          return jsonResponse({ runner_id: runnerId, source: "container", ...live }, 200);
        }
      } catch {
        // Container unavailable or sleeping: fall back to synced private R2 artifacts.
      }

      const r2Fallback = await readJobStatusFromR2(env.LOFT_TRAINING_DATA, jobId);
      if (r2Fallback) {
        return jsonResponse({ runner_id: runnerId, ...r2Fallback, source: "r2_fallback" }, 200);
      }
      return jsonResponse({ error: "job_not_found", job_id: jobId }, 404);
    }

    // GET /jobs/:id/events
    if (request.method === "GET" && action === "events") {
      const tail = parseTailParam(url);
      if (url.searchParams.get("source") === "r2") {
        const r2Events = await readJobEventsFromR2(env.LOFT_TRAINING_DATA, jobId, tail);
        if (!r2Events) {
          return jsonResponse({ error: "events_not_found", job_id: jobId }, 404);
        }
        return jsonResponse(r2Events, 200);
      }

      try {
        const res = await container.fetch(
          forwardRequest(
            request,
            `/jobs/${encodeURIComponent(jobId)}/events?tail=${tail}`,
          ),
        );
        if (res.ok) {
          const live = (await res.json()) as Record<string, unknown>;
          return jsonResponse({ runner_id: runnerId, source: "container", ...live }, 200);
        }
      } catch {
        // Fall back to private R2 artifact if container has recycled.
      }

      const r2Fallback = await readJobEventsFromR2(env.LOFT_TRAINING_DATA, jobId, tail);
      if (r2Fallback) {
        return jsonResponse({ runner_id: runnerId, ...r2Fallback, source: "r2_fallback" }, 200);
      }
      return jsonResponse({ error: "events_not_found", job_id: jobId }, 404);
    }

    // POST /jobs/:id/stop
    if (request.method === "POST" && action === "stop") {
      const bodyText = await request.text();
      const res = await container.fetch(
        forwardRequest(
          request,
          `/jobs/${encodeURIComponent(jobId)}/stop`,
          bodyText || "{}",
        ),
      );
      const data = await res.json().catch(() => ({ raw_status: res.status }));

      const existingMeta =
        ((await readR2Json(
          env.LOFT_TRAINING_DATA,
          `runs/${jobId}/runner_meta.json`,
        )) as Record<string, unknown> | null) ?? {};
      await env.LOFT_TRAINING_DATA.put(
        `runs/${jobId}/runner_meta.json`,
        JSON.stringify(
          {
            ...existingMeta,
            job_id: jobId,
            runner_id: runnerId,
            stop_requested_at: new Date().toISOString(),
          },
          null,
          2,
        ) + "\n",
        { httpMetadata: { contentType: "application/json" } },
      );

      return jsonResponse(
        {
          runner_id: runnerId,
          ...(typeof data === "object" && data !== null ? data : { result: data }),
        },
        res.status,
      );
    }

    return jsonResponse({ error: "method_not_allowed" }, 405);
  },
} satisfies ExportedHandler<Env>;
