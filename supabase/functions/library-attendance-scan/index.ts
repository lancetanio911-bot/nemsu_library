
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type IdentifierType = "school_barcode" | "faculty_qr";

function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
    },
  });
}

async function generateHmac(
  value: string,
  secret: string,
): Promise<string> {
  const encoder = new TextEncoder();

  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(value),
  );

  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function isIdentifierType(
  value: unknown,
): value is IdentifierType {
  return value === "school_barcode" || value === "faculty_qr";
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (request.method !== "POST") {
    return jsonResponse(
      { success: false, message: "Method not allowed." },
      405,
    );
  }

  try {
    const authorization = request.headers.get("Authorization");

    if (!authorization?.startsWith("Bearer ")) {
      return jsonResponse(
        { success: false, message: "Authentication required." },
        401,
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const hmacSecret = Deno.env.get("IDENTIFIER_HMAC_SECRET");

    if (!supabaseUrl || !supabaseAnonKey || !hmacSecret) {
      console.error("Required server configuration is missing.");

      return jsonResponse(
        { success: false, message: "Server configuration error." },
        500,
      );
    }

    const supabase = createClient(
      supabaseUrl,
      supabaseAnonKey,
      {
        global: {
          headers: { Authorization: authorization },
        },
        auth: {
          persistSession: false,
          autoRefreshToken: false,
        },
      },
    );

    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();

    if (authError || !user) {
      return jsonResponse(
        { success: false, message: "Invalid or expired session." },
        401,
      );
    }

    const { data: callerProfile, error: profileError } = await supabase
      .from("user_profiles")
      .select("role, account_status")
      .eq("id", user.id)
      .maybeSingle();

    if (
      profileError ||
      !callerProfile ||
      callerProfile.role !== "admin" ||
      callerProfile.account_status !== "active"
    ) {
      return jsonResponse(
        { success: false, message: "Administrator access required." },
        403,
      );
    }

    const body = await request.json();

    if (typeof body !== "object" || body === null) {
      return jsonResponse(
        { success: false, message: "Invalid request body." },
        400,
      );
    }

    // ADMIN GENERATES A CODE FOR A SELECTED USER.
    if (body.action === "generate") {
      const targetUserId = body.target_user_id;
      const identifierType = body.identifier_type;

      if (
        typeof targetUserId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
          targetUserId,
        )
      ) {
        return jsonResponse(
          { success: false, message: "Invalid target user ID." },
          400,
        );
      }

      if (!isIdentifierType(identifierType)) {
        return jsonResponse(
          { success: false, message: "Invalid identifier type." },
          400,
        );
      }

      // Generate a stable, opaque identifier for the target user.
      const identifier = await generateHmac(
        `display:v1:${targetUserId}:${identifierType}`,
        hmacSecret,
      );

      // Generate the separate hash stored in the database.
      const identifierHash = await generateHmac(
        `lookup:v1:${identifier}`,
        hmacSecret,
      );

      const { data, error } = await supabase.rpc(
        "register_my_library_identifier",
        {
          p_target_user_id: targetUserId,
          p_identifier_type: identifierType,
          p_identifier_hash: identifierHash,
        },
      );

      if (error) {
        console.error(
          "Identifier registration failed:",
          error.message,
        );

        return jsonResponse(
          {
            success: false,
            message: "Unable to register the identifier.",
          },
          400,
        );
      }

      return jsonResponse({
        success: true,
        identifier,
        identifier_type: identifierType,
        target_user_id: targetUserId,
        registration: data,
      });
    }

    // ADMIN SCANS A STUDENT BARCODE OR FACULTY QR CODE.
    if (body.action === "scan") {
      const identifier = body.identifier;

      if (
        typeof identifier !== "string" ||
        identifier.trim().length === 0 ||
        identifier.length > 512
      ) {
        return jsonResponse(
          { success: false, message: "Invalid identifier." },
          400,
        );
      }

      const identifierHash = await generateHmac(
        `lookup:v1:${identifier.trim()}`,
        hmacSecret,
      );

      const { data, error } = await supabase.rpc(
        "process_library_attendance_scan",
        {
          p_identifier_hash: identifierHash,
        },
      );

      if (error) {
        console.error(
          "Attendance processing failed:",
          error.message,
        );

        return jsonResponse(
          {
            success: false,
            message: "Unable to process attendance scan.",
          },
          400,
        );
      }

      return jsonResponse(
        data as Record<string, unknown>,
      );
    }

    return jsonResponse(
      {
        success: false,
        message: "Invalid action.",
      },
      400,
    );
  } catch (error) {
    console.error(
      "Library attendance request failed:",
      error instanceof Error ? error.message : "Unknown error",
    );

    return jsonResponse(
      {
        success: false,
        message: "An unexpected server error occurred.",
      },
      500,
    );
  }
});
