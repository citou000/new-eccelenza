import { Navigate } from "react-router";
import { useAuth } from "@/hooks/useAuth";
import LoadingSpinner from "@/components/LoadingSpinner";

export default function HomeRedirect() {
  const { user, loading } = useAuth();

  if (loading) {
    return (
        <div className="flex h-screen w-full items-center justify-center bg-gray-50">
          <LoadingSpinner />
        </div>
    );
  }

  if (!user) {
    return <Navigate to="/login" replace />;
  }

  return <Navigate to="/store" replace />;
}