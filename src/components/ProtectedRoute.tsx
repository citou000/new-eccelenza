import { Navigate, Outlet, useLocation } from "react-router";
import { useAuth } from "@/hooks/useAuth";
import { EXPLICIT_LOGOUT_FLAG, getSafeReturnPath } from "@/utils/authRedirect";
import LoadingSpinner from "./LoadingSpinner";

export const ProtectedRoute = () => {
  const { user, loading } = useAuth();
  const location = useLocation();

  if (loading) {
    return (
      <div className="flex h-screen w-full items-center justify-center">
        <span className="text-gray-500 font-medium">
          <LoadingSpinner />
        </span>
      </div>
    );
  }

  if (!user) {
    const explicitLogout = sessionStorage.getItem(EXPLICIT_LOGOUT_FLAG) === "1";
    return (
      <Navigate
        to="/login"
        state={
          explicitLogout
            ? undefined
            : { from: `${location.pathname}${location.search}${location.hash}` }
        }
        replace
      />
    );
  }

  return <Outlet />;
};

export const JoinTeamRoute = () => {
  const { user, loading } = useAuth();
  const location = useLocation();

  if (loading) {
    return (
      <div className="flex h-screen w-full items-center justify-center">
        <div className="text-gray-500 font-medium">
          <LoadingSpinner />
        </div>
      </div>
    );
  }

  if (!user) {
    const explicitLogout = sessionStorage.getItem(EXPLICIT_LOGOUT_FLAG) === "1";
    return (
      <Navigate
        to="/login"
        state={
          explicitLogout
            ? undefined
            : { from: `${location.pathname}${location.search}${location.hash}` }
        }
        replace
      />
    );
  }
  return <Outlet />;
};

export const PublicRoute = () => {
  const { user, loading } = useAuth();
  const location = useLocation();

  if (loading) {
    return (
      <div className="flex h-screen w-full items-center justify-center">
        <div className="text-gray-500 font-medium">
          <LoadingSpinner />
        </div>
      </div>
    );
  }

  if (user) {
    const explicitLogout = sessionStorage.getItem(EXPLICIT_LOGOUT_FLAG) === "1";
    if (explicitLogout) sessionStorage.removeItem(EXPLICIT_LOGOUT_FLAG);
    const state = location.state as { from?: unknown } | null;
    const returnTo = explicitLogout ? "/" : (getSafeReturnPath(state?.from) ?? "/");
    return <Navigate to={returnTo} replace />;
  }

  return <Outlet />;
};
