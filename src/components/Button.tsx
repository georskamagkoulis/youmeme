import type { ButtonHTMLAttributes } from 'react'

interface Props extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: 'primary' | 'secondary' | 'ghost'
  pending?: boolean
}

export function Button({ variant = 'primary', pending = false, disabled, onClick, className = '', children, ...rest }: Props) {
  return (
    <button
      type="button"
      {...rest}
      className={`btn btn-${variant} ${className}`}
      disabled={disabled || pending}
      aria-busy={pending || undefined}
      onClick={(e) => {
        navigator.vibrate?.(10)
        onClick?.(e)
      }}
    >
      {children}
    </button>
  )
}
