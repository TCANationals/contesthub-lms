/*
 * Copyright (C) 2025 - present Instructure, Inc.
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
import saveMediaRecording from '@instructure/canvas-media/es/saveMediaRecording'
import {MediaSources} from './types'

export type StoreProp = {
  jwt: string
  host: string
  contextId: string
  contextType: string
}
export type UploadData = {
  theFile?: File
  fileUrl?: string
}
export const panels = ['COMPUTER', 'course_media', 'user_media']
export type UploadFilePanelIds = (typeof panels)[number]

const handleComputerUpload = async (uploadData: UploadData, storeProps: StoreProp) => {
  const {theFile} = uploadData

  if (!theFile) {
    throw new Error('No file provided for upload')
  }

  try {
    const {contextId, contextType} = storeProps

    const result = await new Promise<any>((resolve, reject) => {
      const doneCallback = (err: any, data: any) => (err ? reject(err) : resolve(data))
      saveMediaRecording(theFile, {contextId, contextType}, doneCallback)
    })
    if (!result.mediaObject?.embedded_iframe_url) {
      throw new Error('No iframe media URL given')
    }
    const mediaId = result.mediaObject.media_object.media_id
    const src = result.mediaObject.embedded_iframe_url
    return {mediaId, src, attachment_id: result.mediaObject.media_object.attachment_id}
  } catch (error) {
    console.error('Media upload error details:', error)
    throw new Error('Failed to upload the media file, please try again')
  }
}

const handleCourseMediaUpload = async (uploadData: UploadData) => {
  const {fileUrl} = uploadData
  const attachment_id = fileUrl?.match(/^\/media_attachments_iframe\/(\d+)$/)?.[1]
  if (!attachment_id) {
    throw new Error('No attachment ID found in the file URL')
  }

  return attachment_id
}

export const handleMediaSubmit = async (
  selectedPanel: UploadFilePanelIds,
  uploadData: UploadData,
  storeProps: StoreProp,
): Promise<MediaSources> => {
  switch (selectedPanel) {
    case 'COMPUTER': {
      return handleComputerUpload(uploadData, storeProps)
    }
    case 'user_media':
    case 'course_media': {
      const attachment_id = await handleCourseMediaUpload(uploadData)
      return {attachment_id, src: uploadData.fileUrl} // save both attachment_id and src for now
    }
    default:
      throw new Error('Expected a local media attachment')
  }
}
