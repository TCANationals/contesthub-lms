import {loadDocPreview} from '../doc_previews'

describe('document previews', () => {
  it('opens an authenticated local submission attempt in an accessible frame', () => {
    const container = document.createElement('div')
    const path = '/private_documents/17?attempt=2&submission_id=14'
    loadDocPreview(container, {document_preview_url: path, attachment_name: 'diagram.vsdx'})
    const frame = container.querySelector('iframe')
    expect(frame.getAttribute('src')).toBe(path)
    expect(frame.getAttribute('aria-label')).toContain('diagram.vsdx')
  })

  it.each([
    'javascript:alert(1)',
    'https://outside.example/private_documents/17',
    '//outside.example/private_documents/17',
    '/private_documents/17/../../login',
    '/private_documents/17%2f../login',
    '/private_documents/17?download=1',
    '/files/17/download',
  ])('rejects a non-preview target: %s', target => {
    const container = document.createElement('div')
    loadDocPreview(container, {document_preview_url: target, attachment_id: '17'})
    expect(container.querySelector('iframe')).toBeNull()
    expect(container.textContent).toContain('cannot be displayed')
  })
})
