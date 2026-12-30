// Sign-in check and calls to external APIs. Secrets come from the environment only.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.1";

export class RequestError extends Error {
  status: number;
  constructor(message: string, status = 400) {
    super(message);
    this.status = status;
  }
}

export async function getAuthenticatedUser(req: Request) {
  const authorization = req.headers.get("Authorization");
  const token = authorization?.match(/^Bearer\s+(.+)$/i)?.[1];
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!token || !url || !anonKey) {
    throw new RequestError("سجّل الدخول بحساب عضو في النادي أولًا.", 401);
  }
  const client = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization! } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  let result;
  try {
    result = await client.auth.getUser(token);
  } catch (error) {
    console.error("Authentication verification request failed:", error);
    throw new RequestError("تعذر التحقق من جلسة الدخول؛ حاول مرة أخرى.", 503);
  }
  if (result.error || !result.data.user) {
    throw new RequestError("جلسة الدخول غير صالحة؛ سجّل الدخول مجددًا.", 401);
  }
  return result.data.user;
}

const MODELS = [
  "gemini-3.5-flash-lite",
  "gemini-3.1-flash-lite",
  "gemini-flash-lite-latest",
  "gemini-3.8-flash",
  "gemini-flash-latest",
  "gemini-3-flash-preview",
];

// Returns null when no Gemini key is configured.
export async function askModel(prompt: string, jsonMode = false): Promise<string | null> {
  const geminiKey = Deno.env.get("GEMINI_API_KEY")?.trim();
  if (!geminiKey) return null;
  const deadline = Date.now() + 21_000;
  for (const model of MODELS) {
    const remaining = deadline - Date.now();
    if (remaining <= 0) break;
    try {
      const response = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json", "x-goog-api-key": geminiKey },
          body: JSON.stringify({
            contents: [{ role: "user", parts: [{ text: prompt }] }],
            generationConfig: {
              temperature: 0.7,
              ...(jsonMode ? { responseMimeType: "application/json" } : {}),
            },
          }),
          signal: AbortSignal.timeout(Math.min(10_000, remaining)),
        },
      );
      if (!response.ok) {
        console.error(`Gemini ${model} failed with HTTP ${response.status}: ${await response.text()}`);
        continue;
      }
      const result = await response.json();
      const text = result?.candidates?.[0]?.content?.parts
        ?.map((part: { text?: string }) => part.text || "")
        .join("")
        .trim();
      if (text) {
        console.log("Using model:", model);
        return text;
      }
      console.error(`Gemini ${model} returned no text.`);
    } catch (error) {
      console.error(`Gemini ${model} request failed:`, error);
    }
  }
  throw new RequestError("تعذر إكمال طلب Gemini باستخدام النماذج المتاحة؛ حاول لاحقًا.", 502);
}

export function googleBooksUrl(query: string): string {
  const url = new URL("https://www.googleapis.com/books/v1/volumes");
  url.searchParams.set("q", query);
  url.searchParams.set("maxResults", "10");
  const apiKey = Deno.env.get("GOOGLE_BOOKS_API_KEY")?.trim();
  if (apiKey) url.searchParams.set("key", apiKey);
  return url.toString();
}
