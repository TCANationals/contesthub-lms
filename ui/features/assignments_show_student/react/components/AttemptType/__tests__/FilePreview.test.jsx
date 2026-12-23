/*
 * Copyright (C) 2019 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import FilePreview from '../FilePreview'
import {fireEvent, render, screen, act, within} from '@testing-library/react'
import React from 'react'
import {mockSubmission} from '@canvas/assignments/graphql/studentMocks'
import {MockedQueryProvider} from '@canvas/test-utils/query'

const files = [
  {
    _id: '1',
    displayName: 'file_1.png',
    id: '1',
    mimeClass: 'image',
    submissionPreviewUrl: '/preview_url',
    thumbnailUrl: '/thumbnail_url',
    url: '/url',
    size: '670 Bytes',
  },
  {
    _id: '2',
    displayName: 'file_2.zip',
    id: '2',
    mimeClass: 'file',
    url: '/url',
    size: '107 GB',
  },
  {
    _id: '3',
    displayName: 'file_2.zip',
    id: '3',
    mimeClass: 'file',
    url: '/url',
    size: '10 GB',
  },
]

// Override default URL mock
const resolvers = () => ({
  File: {
    submissionPreviewUrl: ({$ref}) => files[$ref.key - 1].submissionPreviewUrl,
    thumbnailUrl: ({$ref}) => files[$ref.key - 1].thumbnailUrl,
  },
})

const mockSubmissionWithResolvers = overrides => mockSubmission(overrides, resolvers)

describe('FilePreview', () => {
  beforeEach(() => {
    vi.useFakeTimers({shouldAdvanceTime: true})
  })

  afterEach(async () => {
    // Flush all pending timers from InstUI transitions before cleanup
    // Use runAllTimers to ensure nested timers are also flushed
    await act(async () => {
      vi.runAllTimers()
    })
    vi.useRealTimers()
  })

  it('renders a message if there are no files to display', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: []},
      }),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByText('No Submission')).toBeInTheDocument()
  })

  it('renders the appropriate file icons', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: files},
      }),
    }
    const {container} = render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByTestId('uploaded_files_table')).toBeInTheDocument()

    // renders a thumbnail for the file with a preview url
    expect(screen.getByTestId('uploaded_files_table')).toContainElement(
      container.querySelector('img[alt="file_1.png preview"]'),
    )

    // renders an icon for the file without a preview url
    expect(screen.getByTestId('uploaded_files_table')).toContainElement(
      container.querySelector('svg[name="IconPaperclip"]'),
    )
  })

  it('renders the file table even with only one file', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: [files[0]]},
      }),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByTestId('uploaded_files_table')).toBeInTheDocument()
  })

  it('renders the size of each file being uploaded', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: files, submissionType: 'online_upload', attempt: 1},
      }),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    const sizes = screen.getAllByTestId('file-size')

    expect(sizes[0].textContent).toBe('670 Bytes')
    expect(sizes[1].textContent).toBe('107 GB')
  })

  it('renders the file preview', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: [files[0]]},
      }),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByTestId('assignments_2_submission_preview')).toBeInTheDocument()
  })

  it('renders no preview available if the given file has no preview url', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: [files[1]]},
      }),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByText('Preview Unavailable')).toBeInTheDocument()
  })

  it('renders a download button in the table for all files', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({Submission: {attachments: [files[1]]}}),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByText('Preview Unavailable')).toBeInTheDocument()
    const downloadCell = screen.getByTestId('download-file')
    expect(downloadCell).toBeInTheDocument()
    const downloadButton = within(downloadCell).getByText('Download').closest('a')
    expect(downloadButton).toHaveAttribute('href', '/url')
  })

  it('changes the preview when a different file icon is clicked', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: files},
      }),
    }
    const {container} = render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    expect(screen.getByTestId('assignments_2_submission_preview')).toBeInTheDocument()

    const secondFileIcon = container.querySelector('svg[name="IconPaperclip"]')
    expect(secondFileIcon).not.toBeNull()
    fireEvent.click(secondFileIcon)

    expect(screen.getByText('Preview Unavailable')).toBeInTheDocument()
  })

  it('displays the first file upload in the preview when switching between attempts', async () => {
    // file[0] = image, file[1] = zip, file[2] = zip
    const propsAttempt1 = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: [files[0], files[1]], attempt: 1},
      }),
    }

    const propsAttempt2 = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: files, attempt: 2},
      }),
    }

    const {rerender, container} = render(
      <MockedQueryProvider>
        <FilePreview {...propsAttempt2} />
      </MockedQueryProvider>,
    )

    const thirdFileIcon = container.querySelectorAll('svg[name="IconPaperclip"]')[1]
    fireEvent.click(thirdFileIcon)

    rerender(
      <MockedQueryProvider>
        <FilePreview {...propsAttempt1} />
      </MockedQueryProvider>,
    )

    const iframe = container.querySelector('iframe')
    expect(iframe).toHaveAttribute('src', '/preview_url')
  })

  it('renders filename as plain text (not clickable) when only one file', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: [files[0]]},
      }),
    }
    const {container} = render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    const table = screen.getByTestId('uploaded_files_table')
    expect(table).toBeInTheDocument()

    // Filename should not be wrapped in a Link - check that there's no link with the filename
    const fileNameLinks = container.querySelectorAll('a')
    const fileNameTextInLinks = Array.from(fileNameLinks).filter(link =>
      link.textContent.includes('file_1.png'),
    )
    // Should only find the download link, not a filename link
    expect(fileNameTextInLinks).toHaveLength(0)
  })

  it('renders filenames as clickable links when multiple files', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: files},
      }),
    }
    const {container} = render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    // Find all elements with file_1.png text - should include icon button and filename link
    const fileNameElements = screen.getAllByText(/file_1.png/i)
    expect(fileNameElements.length).toBeGreaterThan(1) // Icon button + filename link

    // Find the clickable link by looking for the element that's in a Link component (has onClick)
    const fileNameLink =
      fileNameElements.find(el => el.closest('a')) || fileNameElements[0].closest('a')

    // Clicking the filename link should work (just verify no error)
    if (fileNameLink) {
      fireEvent.click(fileNameLink)
    }
    expect(screen.getByTestId('assignments_2_submission_preview')).toBeInTheDocument()
  })

  it('renders download buttons for all files in the table', async () => {
    const props = {
      submission: await mockSubmissionWithResolvers({
        Submission: {attachments: files},
      }),
    }
    render(
      <MockedQueryProvider>
        <FilePreview {...props} />
      </MockedQueryProvider>,
    )

    const downloadTexts = screen.getAllByText('Download')
    expect(downloadTexts).toHaveLength(3) // One for each file
    downloadTexts.forEach(text => {
      const downloadButton = text.closest('a')
      expect(downloadButton).toHaveAttribute('href', '/url')
    })
  })
})
