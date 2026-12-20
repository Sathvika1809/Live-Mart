import { useEffect, useRef, useState } from "react";
import { supabase } from "@/utils/supabaseClient";

function getDashboardPath(role?: string | null) {
  switch (role) {
    case "customer":
      return "/customer";
    case "retailer":
      return "/retailer";
    case "wholesaler":
      return "/wholesaler";
    case "delivery_partner":
      return "/delivery-dashboard";
    default:
      return "/login";
  }
}

export default function AuthCallback() {
  const ranRef = useRef(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (ranRef.current) return;
    ranRef.current = true;

    async function handleAuth() {
      try {
        const hashParams = new URLSearchParams(window.location.hash.replace(/^#/, ""));
        const accessToken = hashParams.get("access_token");
        const refreshToken = hashParams.get("refresh_token");

        let session = null;

        if (accessToken && refreshToken) {
          const { data, error: setErr } = await supabase.auth.setSession({
            access_token: accessToken,
            refresh_token: refreshToken,
          });
          if (setErr) throw setErr;
          session = data.session;
        } else {
          const { data, error: getErr } = await supabase.auth.getSession();
          if (getErr) throw getErr;
          session = data.session;
        }

        if (!session?.user) {
          window.location.replace("/login");
          return;
        }

        const { data: userData } = await supabase
          .from("users")
          .select("role")
          .eq("auth_id", session.user.id)
          .maybeSingle();

        if (!userData?.role) {
          // New Google/magic-link user: send to /login to complete profile
          window.location.replace("/login");
          return;
        }

        window.location.replace(getDashboardPath(userData.role));
      } catch (err: any) {
        console.error("Auth callback error:", err);
        setError(err?.message || "Could not finish signing you in.");
      }
    }

    handleAuth();
  }, []);

  if (error) {
    return (
      <div className="flex flex-col gap-4 justify-center items-center h-screen text-center px-4">
        <p className="text-red-400 font-semibold">{error}</p>
        <button
          onClick={() => window.location.replace("/login")}
          className="px-4 py-2 rounded-lg bg-primary text-white font-semibold"
        >
          Back to Login
        </button>
      </div>
    );
  }

  return (
    <div className="flex justify-center items-center h-screen text-lg text-foreground">
      Signing you in…
    </div>
  );
}
