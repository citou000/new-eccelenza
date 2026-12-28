import { Outlet } from "react-router";
import AppHeader from "@/components/AppHeader";

export default function TopBarLayout() {
  return (
    <div className="flex min-h-screen w-full flex-col bg-gray-50">
      <AppHeader />
      <main className="min-w-0 flex-1">
        <Outlet />
      </main>
    </div>
  );
}
