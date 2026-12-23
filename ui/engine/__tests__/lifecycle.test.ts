import {oncePerPage, up} from '../lifecycle'

describe('engine startup', () => {
  it('shares prerequisites, forwards positional results and tears down dependents first', async () => {
    const stopped: string[] = []
    const locale = {
      requires: [],
      up: vi.fn(async () => ({
        value: 'fr',
        down: () => {
          stopped.push('locale')
        },
      })),
    }
    const translations = {
      requires: [locale],
      up: (language: unknown) => ({
        value: `${language}.json`,
        down: async () => {
          stopped.push('translations')
        },
      }),
    }
    const result = await up({
      requires: [translations, locale],
      up: (...inputs) => ({value: inputs}),
    })
    expect(result.value).toEqual(['fr.json', 'fr'])
    expect(locale.up).toHaveBeenCalledTimes(1)
    await result.down()
    expect(stopped).toEqual(['translations', 'locale'])
  })

  it('shares pending page initialization across separate bundles', async () => {
    const initialize = vi.fn(async () => ({value: 'ready'}))
    const key = 'test-shared-bundles'
    const first = oncePerPage(key, initialize)
    const second = oncePerPage(key, initialize)
    const pending = first()
    expect(second()).toBe(pending)
    await expect(pending).resolves.toEqual({value: 'ready'})
    expect(initialize).toHaveBeenCalledTimes(1)
  })

  it('does not start bundles after a failed prerequisite', async () => {
    const startBundles = vi.fn()
    const failure = new Error('initialization failed')
    const prerequisite = {requires: [], up: () => Promise.reject(failure)}
    await expect(up({requires: [prerequisite], up: startBundles})).rejects.toBe(failure)
    expect(startBundles).not.toHaveBeenCalled()
  })
})
