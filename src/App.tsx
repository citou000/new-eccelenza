import "@/index.css";
import { Routes, Route, Navigate } from "react-router";

import AuthPage from "@/pages/AuthPage";
import DashboardLayout from "@/layouts/DashboardLayout";
import TopBarLayout from "@/layouts/TopBarLayout";
import StoreWorkspacePage from "@/pages/StoreWorkspacePage";
import InventoryPage from "@/pages/InventoryPage";
import MovementPage from "@/pages/MovementPage";
import OrderPage from "@/pages/OrderPage";
import SettingPage from "@/pages/SettingPage";
import JoinTeamPage from "@/pages/JoinTeamPage";
import Login from "@/components/Login";
import SignUp from "@/components/SignUp";
import NotFoundPage from "@/pages/NotFoundPage";
import ChangePassword from "@/components/ChangePassword";
import HomeRedirect from "@/components/HomeRedirect";
import AcceptInvitationPage from "@/pages/AcceptInvitationPage";
import StoreTeamPage from "@/pages/StoreTeamPage";
import ClientManagementPage from "@/pages/ClientManagementPage";
import WorkspaceRoleRoute from "@/components/WorkspaceRoleRoute";

import { AuthProvider } from "@/context/AuthProvider";
import { ThemeProvider } from "@/context/ThemeContext";
import {
  ProtectedRoute,
  JoinTeamRoute,
  PublicRoute,
} from "./components/ProtectedRoute";
import StoreList from "@/pages/StoreList.tsx";
import { Toaster } from "sonner";
import InventoryLayout from "@/layouts/InventoryLayout.tsx";

function App() {
  return (
    <ThemeProvider>
      <AuthProvider>
        <Toaster position={"top-center"} />
        <div className="min-h-screen w-full">
          <Routes>
            {/* 1. Routes Publiques */}
            <Route element={<PublicRoute />}>
              <Route element={<AuthPage />}>
                <Route path="/login" element={<Login />} />
                <Route path="/signup" element={<SignUp />} />
                <Route path="/forgot-password" element={<ChangePassword />} />
              </Route>
            </Route>

            {/* 2. Route Intermédiaire (Rejoindre un magasin) */}
            <Route element={<JoinTeamRoute />}>
              <Route element={<TopBarLayout />}>
                <Route path="/join-team" element={<JoinTeamPage />} />
              </Route>
            </Route>
            <Route
              path="/accept-invitation"
              element={<AcceptInvitationPage />}
            />

            {/* 3. Routes Protégées avec l'ID du magasin ou du client dans l'URL */}
            <Route element={<ProtectedRoute />}>
              <Route path="/" element={<HomeRedirect />} />
              <Route element={<TopBarLayout />}>
                <Route path="/store" element={<StoreList />} />
                <Route path="/settings" element={<SettingPage />} />
              </Route>

              <Route path="/store/:id">
                <Route element={<DashboardLayout />}>
                  <Route index element={<StoreWorkspacePage />} />
                  <Route
                    path="settings"
                    element={<SettingPage showStoreSettings />}
                  />
                  <Route
                    element={<WorkspaceRoleRoute permission="manage_team" />}
                  >
                    <Route path="team" element={<StoreTeamPage />} />
                  </Route>
                  <Route
                    element={<WorkspaceRoleRoute permission="manage_clients" />}
                  >
                    <Route path="clients" element={<ClientManagementPage />} />
                  </Route>
                </Route>
                <Route element={<InventoryLayout />}>
                  <Route
                    element={<WorkspaceRoleRoute permission="manage_stock" />}
                  >
                    <Route path={"inventory"} element={<InventoryPage />} />
                    <Route path={"movement"} element={<MovementPage />} />
                  </Route>
                </Route>
                <Route element={<DashboardLayout />}>
                  <Route
                    element={<WorkspaceRoleRoute permission="manage_orders" />}
                  >
                    <Route path="order" element={<OrderPage />} />
                  </Route>
                </Route>
              </Route>
            </Route>

            <Route path="/404" element={<NotFoundPage />} />
            <Route path="*" element={<Navigate to="/404" replace />} />
          </Routes>
        </div>
      </AuthProvider>
    </ThemeProvider>
  );
}

export default App;
