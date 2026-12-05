import { act, renderHook, waitFor } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import { readRoute } from '../lib/navigation'
import { useWorkspaceRoute } from './useWorkspaceRoute'

describe('hash routes', () => {
  it('normalizes empty or unknown pages without dropping the password reset query', async () => {
    window.history.replaceState(null, '', '/?resetToken=keep-me#/unknown')
    const { result } = renderHook(() => useWorkspaceRoute(true))
    await waitFor(() => expect(window.location.hash).toBe('#/dashboard'))
    expect(window.location.search).toBe('?resetToken=keep-me')
    expect(result.current.page).toBe('dashboard')
  })
  it('preserves a valid task filter and ignores it on other pages', () => {
    expect(readRoute('#/tasks?deadline=overdue')).toEqual({ page: 'tasks', deadline: 'overdue' })
    expect(readRoute('#/notes?deadline=week')).toEqual({ page: 'notes', deadline: 'all' })
    expect(readRoute('#/tasks?deadline=invalid')).toEqual({ page: 'tasks', deadline: 'all' })
    expect(readRoute('#/plan?deadline=week')).toEqual({ page: 'plan', deadline: 'all' })
  })
  it('handles navigation, browser Back and Forward', async () => {
    window.history.replaceState(null, '', '/#/dashboard')
    const { result } = renderHook(() => useWorkspaceRoute(true))
    act(() => result.current.navigate('tasks', 'week'))
    await waitFor(() => expect(result.current.page).toBe('tasks'))
    await act(async () => { window.history.back() })
    await waitFor(() => expect(result.current.page).toBe('dashboard'))
    await act(async () => { window.history.forward() })
    await waitFor(() => expect(result.current.deadline).toBe('week'))
  })
  it.each(['', '#/dashboard', '#/tasks?deadline=overdue', '#/login'])('redirects guests from "%s" to login and keeps it after remount', async hash => {
    window.history.replaceState(null, '', `/${hash}`)
    const { unmount } = renderHook(() => useWorkspaceRoute(false))
    await waitFor(() => expect(window.location.hash).toBe('#/login'))
    unmount()
    renderHook(() => useWorkspaceRoute(false))
    expect(window.location.hash).toBe('#/login')
  })
  it('returns to dashboard after login and to login when the session ends', async () => {
    window.history.replaceState(null, '', '/#/login')
    const { result, rerender } = renderHook(({ authenticated }) => useWorkspaceRoute(authenticated), {
      initialProps: { authenticated: false }
    })
    rerender({ authenticated: true })
    await waitFor(() => expect(window.location.hash).toBe('#/dashboard'))
    expect(result.current.page).toBe('dashboard')
    act(() => result.current.navigate('notes'))
    await waitFor(() => expect(window.location.hash).toBe('#/notes'))
    rerender({ authenticated: false })
    await waitFor(() => expect(window.location.hash).toBe('#/login'))
    await act(async () => { window.history.back() })
    await waitFor(() => expect(window.location.hash).toBe('#/login'))
    await act(async () => { window.history.forward() })
    await waitFor(() => expect(window.location.hash).toBe('#/login'))
  })
  it('redirects an authenticated session away from login without replacing a valid workspace route', async () => {
    window.history.replaceState(null, '', '/#/tasks?deadline=overdue')
    const { result } = renderHook(() => useWorkspaceRoute(true))
    expect(result.current.page).toBe('tasks')
    expect(result.current.deadline).toBe('overdue')
    await act(async () => { window.location.hash = '#/login' })
    await waitFor(() => expect(window.location.hash).toBe('#/dashboard'))
    expect(result.current.page).toBe('dashboard')
  })
  it('keeps the password reset query while redirecting a guest to login', async () => {
    window.history.replaceState(null, '', '/?resetToken=keep-me#/dashboard')
    renderHook(() => useWorkspaceRoute(false))
    await waitFor(() => expect(window.location.hash).toBe('#/login'))
    expect(window.location.search).toBe('?resetToken=keep-me')
  })
})
