import '@testing-library/jest-dom'
import {vi} from 'vitest'

if (typeof DataTransferItem === 'undefined') {
  Object.defineProperty(globalThis, 'DataTransferItem', {value: class DataTransferItem {}, configurable: true, writable: true})
}

// Mock ResizeObserver for TruncateText component
global.ResizeObserver = class ResizeObserver {
  observe() {}
  unobserve() {}
  disconnect() {}
}

// Mock HTMLCanvasElement for TruncateText component
HTMLCanvasElement.prototype.getContext = vi.fn(() => ({
  measureText: vi.fn(() => ({width: 100})),
})) as any

if (typeof window.URL.createObjectURL === 'undefined') {
  Object.defineProperty(window.URL, 'createObjectURL', {value: () => 'http://example.com/whatever'})
}

if (typeof window.scroll === 'undefined') {
  window.scroll = vi.fn()
}

if (typeof window.HTMLElement.prototype.scrollIntoView === 'undefined') {
  window.HTMLElement.prototype.scrollIntoView = () => {}
}
