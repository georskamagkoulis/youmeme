import { QRCodeSVG } from 'qrcode.react'

interface Props {
  link: string
  title: string
}

/**
 * The join QR code. In its own file so the QR library (about 27 KB) is only
 * downloaded when someone taps the QR icon (the lobby loads this lazily).
 */
export function JoinQr({ link, title }: Props) {
  return <QRCodeSVG value={link} size={200} marginSize={2} title={title} />
}
