type Cleanup = () => void | Promise<void>
type Result = {value?: unknown; down?: Cleanup} | void

export interface Capability {
  requires: Capability[]
  up: (...inputs: unknown[]) => Result | Promise<Result>
}

// Separate bundles on the same page must wait for the same initialization.
export function oncePerPage(key: string, initialize: () => Promise<Result>) {
  return () => {
    const page = window as Window & {canvasInitializers?: Map<string, Promise<Result>>}
    const pending = (page.canvasInitializers ??= new Map<string, Promise<Result>>())
    let result = pending.get(key)
    if (!result) {
      result = initialize()
      pending.set(key, result)
    }
    return result
  }
}

export async function up(root: Capability) {
  const started = new Map<Capability, Promise<Result>>()
  const cleanups: Cleanup[] = []

  function start(capability: Capability): Promise<Result> {
    const existing = started.get(capability)
    if (existing) return existing

    const task = Promise.all(capability.requires.map(start)).then(async dependencies => {
      const result = await capability.up(...dependencies.map(dep => dep?.value))
      if (result?.down) cleanups.push(result.down)
      return result
    })
    started.set(capability, task)
    return task
  }

  async function down() {
    let cleanup = cleanups.pop()
    while (cleanup) {
      await cleanup()
      cleanup = cleanups.pop()
    }
  }

  const result = await start(root)
  return {value: result?.value, down}
}
