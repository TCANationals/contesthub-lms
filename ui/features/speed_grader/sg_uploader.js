//
// Copyright (C) 2024 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.

import {saveMediaRecording} from '@instructure/canvas-media'
import {useScope as createI18nScope} from '@canvas/i18n'
import {showFlashAlert} from '@canvas/alerts'

const I18n = createI18nScope('sg_uploader')

export default class SGUploader {
  doUploadByFile = (file, submissionId, groupComment, attempt, callback) =>
    saveMediaRecording(file, {contextType: 'user'}, (error, data) => {
      if (error) {
        showFlashAlert({type: 'error', message: I18n.t('Unable to upload recording')})
        return
      }
      const {media_type, media_id} = data.mediaObject.media_object
      callback(submissionId, groupComment, attempt, media_type, media_id)
    })
}