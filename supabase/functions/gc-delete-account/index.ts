import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

type StorageEntry = { name: string; id?: string | null };

async function collectUserObjects(
  admin: ReturnType<typeof createClient>,
  bucket: string,
  prefix: string,
  userId: string,
): Promise<string[]> {
  const paths: string[] = [];
  let offset = 0;
  while (true) {
    const { data, error } = await admin.storage.from(bucket).list(prefix, {
      limit: 1000,
      offset,
    });
    if (error) throw error;
    const entries = (data ?? []) as StorageEntry[];
    for (const item of entries) {
      const path = prefix ? `${prefix}/${item.name}` : item.name;
      if (item.id) {
        const segments = path.split("/");
        if (segments.includes(userId)) paths.push(path);
      } else {
        paths.push(...await collectUserObjects(admin, bucket, path, userId));
      }
    }
    if (entries.length < 1000) break;
    offset += 1000;
  }
  return paths;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization) {
    return new Response(JSON.stringify({ error: "Authentication required" }), {
      status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return new Response(JSON.stringify({ error: "Server configuration is incomplete" }), {
      status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user }, error: userError } = await userClient.auth.getUser();
  if (userError || !user) {
    return new Response(JSON.stringify({ error: "Invalid session" }), {
      status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    // Remove private objects owned by this account before deleting the auth user.
    // Objects shared by a conversation are not removed unless their path is
    // explicitly scoped to this user's UUID.
    const { data: buckets, error: bucketError } = await admin.storage.listBuckets();
    if (bucketError) throw bucketError;
    const availableBuckets = new Set((buckets ?? []).map((bucket) => bucket.name));
    for (const bucket of ["gc-avatars", "gc-profile-banners", "gc-chat-media", "gc-post-media", "gc-reel-media"]) {
      if (!availableBuckets.has(bucket)) continue;
      const paths = await collectUserObjects(admin, bucket, "", user.id);
      for (let offset = 0; offset < paths.length; offset += 100) {
        const { error } = await admin.storage.from(bucket).remove(paths.slice(offset, offset + 100));
        if (error) throw error;
      }
    }

    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
    if (deleteError) throw deleteError;

    return new Response(JSON.stringify({ success: true }), {
      status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (error) {
    console.error("gc-delete-account failed", error);
    return new Response(JSON.stringify({ error: "Account deletion could not be completed" }), {
      status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
