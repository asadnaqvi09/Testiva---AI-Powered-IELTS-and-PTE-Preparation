/// <reference types="vite/client" />

interface ImportMetaEnv {
  /** Production API root, e.g. https://testiva-backend.onrender.com/api/v1 */
  readonly VITE_API_BASE?: string;
  /** Production Socket.IO origin, e.g. https://testiva-backend.onrender.com */
  readonly VITE_SOCKET_URL?: string;
  readonly VITE_DEV_ADMIN_EMAIL?: string;
  readonly VITE_DEV_ADMIN_PASSWORD?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
