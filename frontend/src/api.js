import axios from 'axios'

const API_BASE = import.meta.env.VITE_API_BASE || ''

const api = axios.create({
  baseURL: `${API_BASE}/api/v1`,
  headers: { 'Content-Type': 'application/json' },
})

api.interceptors.request.use((config) => {
  const token = localStorage.getItem('admin_token')
  if (token) {
    config.headers.Authorization = `Bearer ${token}`
  }
  return config
})

api.interceptors.response.use(
  (res) => res,
  (err) => {
    if (err.response?.status === 401) {
      localStorage.removeItem('admin_token')
      window.location.hash = '#/login'
    }
    return Promise.reject(err)
  }
)

export default api

export const adminApi = {
  dashboard: () => api.get('/admin/dashboard'),
  metrics: (params) => api.get('/admin/metrics', { params }),
  users: (params) => api.get('/admin/users', { params }),
  updateUser: (id, data) => api.patch(`/admin/users/${id}`, data),
  updateUserStatus: (id, data) => api.patch(`/admin/users/${id}/status`, data),
  providers: (params) => api.get('/admin/providers', { params }),
  updateProviderStatus: (id, data) => api.patch(`/admin/providers/${id}/status`, data),
  providerConnectStatus: (id) => api.get(`/admin/providers/${id}/connect-status`),
  services: (params) => api.get('/admin/services', { params }),
  service: (id) => api.get(`/admin/services/${id}`),
  deleteService: (id) => api.delete(`/admin/services/${id}`),
  updateService: (id, data) => api.patch(`/admin/services/${id}`, data),
  rideOperations: (params) => api.get('/admin/ride-operations', { params }),
  rideIncidents: (params) => api.get('/admin/ride-operations/incidents', { params }),
  auditLogs: (params) => api.get('/admin/audit-logs', { params }),
  verificationCases: (params) => api.get('/admin/verification/cases', { params }),
  approveVerification: (id) => api.post(`/admin/verification/cases/${id}/approve`),
  rejectVerification: (id, data) => api.post(`/admin/verification/cases/${id}/reject`, data),
}
