import tailwind from "@tailwindcss/vite";
export default {
  plugins: [tailwind()],
  server: {
    host: "0.0.0.0",
    allowedHosts: [".e2b.app"],
    proxy: { "/api": "http://127.0.0.1:8000" },
  },
};
