import { StatusLine } from './StatusLine'

/** Full screen while we wait: status line + gently pulsing logo, never a blank screen. */
export function LoadingScreen({ message }: { message: string }) {
  return (
    <div className="screen">
      <StatusLine>{message}</StatusLine>
      <div className="screen-body">
        <p className="logo logo-pulse" aria-hidden="true">
          <img src="/logo.webp" alt="" decoding="async" width={320} height={232} />
        </p>
      </div>
    </div>
  )
}
