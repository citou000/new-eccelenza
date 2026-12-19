import { useAuth } from "../hooks/useAuth";

export default function DummyPage() {
  const { user, loading } = useAuth();

  if (loading) {
    return <p>Checking authentication...</p>;
  }

  if (!user) {
    return <p>You are not authenticated.</p>;
  }

  return (
    <main>
      <h1>Dashboard</h1>
      <p>Welcome, {user.email}</p>
    </main>
  );
}
