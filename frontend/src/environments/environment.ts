// Production build (used in the container): the browser calls /api on the same
// origin, and nginx forwards it to the backend container. No CORS needed.
export const environment = {
  api_url: '/api',
};
