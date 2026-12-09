export function playbackTarget(position: number, duration: number): number {
  if (!Number.isFinite(position) || !Number.isFinite(duration) || duration <= 0) return 0;
  return Math.max(0, Math.min(position, duration));
}
export function playbackFraction(position: number, duration: number): number {
  return duration > 0 && Number.isFinite(duration) ? playbackTarget(position, duration) / duration : 0;
}
