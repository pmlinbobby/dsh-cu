/**
 * Client half of @local/cu-panel.
 *
 * 右上角的应用内小窗：只在 DSH-CU 正在操作时出现，空闲 8 秒后自动消失。
 * 数据来自本地 dsh-cu 监控服务（默认 http://127.0.0.1:8899）：
 *   GET /status  -> { active, app, wid, age }
 *   GET /frame?wid=...&t=...  -> JPEG 帧
 * 全部操作在用户自己的机器上，不经过网络。
 */
window.__ModuleLoader__.load({
  id: '@local/cu-panel',
  factory(require) {
    const React = require('react')
    const h = React.createElement

    const API = 'http://127.0.0.1:8899'
    const POLL_MS = 800
    const FRAME_MS = 550

    function useStatus() {
      const [status, setStatus] = React.useState(null)
      React.useEffect(() => {
        let alive = true
        async function tick() {
          try {
            const res = await fetch(API + '/status', { cache: 'no-store' })
            const data = await res.json()
            if (alive) setStatus(data)
          } catch (err) {
            if (alive) setStatus(null)
          }
        }
        tick()
        const timer = setInterval(tick, POLL_MS)
        return () => { alive = false; clearInterval(timer) }
      }, [])
      return status
    }

    function Frame(props) {
      const imgRef = React.useRef(null)
      const [n, setN] = React.useState(0)
      React.useEffect(() => {
        const timer = setInterval(() => setN((v) => v + 1), FRAME_MS)
        return () => clearInterval(timer)
      }, [])
      const src = API + '/frame?wid=' + encodeURIComponent(String(props.wid)) + '&t=' + n
      return h('img', {
        ref: imgRef,
        src,
        alt: 'DSH-CU',
        style: {
          width: '100%',
          height: '100%',
          objectFit: 'contain',
          display: 'block',
          borderRadius: 8,
          background: '#000',
        },
      })
    }

    function Panel() {
      const status = useStatus()
      if (!status || !status.ok || !status.active) return null
      return h('div', {
        style: {
          position: 'fixed',
          top: 14,
          right: 14,
          width: 340,
          zIndex: 9999,
          borderRadius: 12,
          overflow: 'hidden',
          boxShadow: '0 8px 30px rgba(0,0,0,0.35)',
          border: '1px solid rgba(255,255,255,0.14)',
          background: 'rgba(20,20,22,0.94)',
          color: '#e8e8ea',
          font: '12px/1.4 -apple-system, "PingFang SC", sans-serif',
          pointerEvents: 'none',
        },
      }, [
        h('div', {
          key: 'bar',
          style: {
            display: 'flex', alignItems: 'center', gap: 6,
            padding: '6px 10px',
            background: 'rgba(255,255,255,0.06)',
            borderBottom: '1px solid rgba(255,255,255,0.08)',
          },
        }, [
          h('span', {
            key: 'dot',
            style: { width: 7, height: 7, borderRadius: 4, background: '#30d158', display: 'inline-block' },
          }),
          h('span', { key: 'name', style: { fontWeight: 600 } }, 'DSH-CU'),
          h('span', { key: 'app', style: { opacity: 0.65, marginLeft: 'auto' } }, status.app || ''),
        ]),
        h('div', { key: 'img', style: { height: 210, background: '#000' } },
          h(Frame, { wid: status.wid })),
      ])
    }

    return {
      inject: ['slots'],
      apply(ctx) {
        ctx.slots.inject('shell.overlay', () => ctx.slots.register({
          name: 'shell.overlay',
          id: 'cu-panel',
          order: 100,
        }, Panel))
      },
    }
  },
})
