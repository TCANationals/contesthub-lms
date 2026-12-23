/*
 * Copyright (C) 2020 - present Instructure, Inc.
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

import {
  getIWorkType,
  isAudio,
  isAudioOrVideo,
  isImage,
  isIWork,
  isText,
  isVideo,
  mediaPlayerURLFromFile,
  getIconFromType,
} from '../fileTypeUtils'
import RCEGlobals from '../../../RCEGlobals'
import {
  IconAudioLine,
  IconDocumentLine,
  IconMsExcelLine,
  IconMsPptLine,
  IconMsWordLine,
  IconPdfLine,
  IconVideoLine,
} from '@instructure/ui-icons'

describe('fileTypeUtils', () => {
  describe('isImage', () => {
    it('detects image types', () => {
      expect(isImage('image')).toBe(true)
      expect(isImage('image/png')).toBe(true)
      expect(isImage('image/jpeg')).toBe(true)
      expect(isImage('image/gif')).toBe(true)
      expect(isImage('image/webp')).toBe(true)
    })

    it('rejects non-image types', () => {
      expect(isImage('text/plain')).toBe(false)
      expect(isImage('application/pdf')).toBe(false)
      expect(isImage('')).toBe(false)
    })
  })

  describe('isAudioOrVideo', () => {
    it('detects audio types', () => {
      expect(isAudioOrVideo('audio')).toBe(true)
      expect(isAudioOrVideo('audio/mp3')).toBe(true)
    })

    it('detects video types', () => {
      expect(isAudioOrVideo('video')).toBe(true)
      expect(isAudioOrVideo('video/mov')).toBe(true)
    })
  })

  describe('isVideo', () => {
    it('detects video types', () => {
      expect(isVideo('video')).toBe(true)
      expect(isVideo('video/mov')).toBe(true)
    })
  })

  describe('isAudio', () => {
    it('detects audio types', () => {
      expect(isAudio('audio')).toBe(true)
      expect(isAudio('audio/mp3')).toBe(true)
    })
  })

  describe('isText', () => {
    it('detects text types', () => {
      expect(isText('text')).toBe(true)
      expect(isText('text/html')).toBe(true)
      expect(isText('text/plain')).toBe(true)
      expect(isText('text/css')).toBe(true)
      expect(isText('text/javascript')).toBe(true)
    })

    it('rejects non-text types', () => {
      expect(isText('application/json')).toBe(false)
      expect(isText('image/png')).toBe(false)
      expect(isText('plain/text')).toBe(false)
      expect(isText('')).toBe(false)
    })
  })

  describe('isIWork', () => {
    it('detects all iWork types', () => {
      expect(isIWork('test.pages')).toBe(true)
      expect(isIWork('test.key')).toBe(true)
      expect(isIWork('test.numbers')).toBe(true)
    })

    it('does not match on non iWork file names', () => {
      expect(isIWork('bad.pages.test')).toBe(false)
      expect(isIWork('nota.keyfile')).toBe(false)
      expect(isIWork('.numbersisnotthisfiletype')).toBe(false)
    })

    it('ignores case', () => {
      expect(isIWork('TEST.PAGES')).toBe(true)
      expect(isIWork('TEST.KEY')).toBe(true)
      expect(isIWork('TEST.NUMBERS')).toBe(true)
    })
  })

  describe('getIWorkType', () => {
    it('returns the proper type for iWork files', () => {
      expect(getIWorkType('test.pages')).toEqual('application/vnd.apple.pages')
      expect(getIWorkType('test.key')).toEqual('application/vnd.apple.keynote')
      expect(getIWorkType('test.numbers')).toEqual('application/vnd.apple.numbers')
    })

    it('ignores case', () => {
      expect(getIWorkType('TEST.PAGES')).toEqual('application/vnd.apple.pages')
      expect(getIWorkType('TEST.KEY')).toEqual('application/vnd.apple.keynote')
      expect(getIWorkType('TEST.NUMBERS')).toEqual('application/vnd.apple.numbers')
    })

    it('returns empty string if there is no extension in filename', () => {
      expect(getIWorkType('badfilename')).toEqual('')
    })

    it('returns empty string if the extension is not iWork', () => {
      expect(getIWorkType('test.txt')).toEqual('')
    })
  })

  describe('getIconFromType', () => {
    it('returns video icon for video types', () => {
      expect(getIconFromType('video/mp4')).toBe(IconVideoLine)
      expect(getIconFromType('video/quicktime')).toBe(IconVideoLine)
    })

    it('returns audio icon for audio types', () => {
      expect(getIconFromType('audio/mp3')).toBe(IconAudioLine)
      expect(getIconFromType('audio/wav')).toBe(IconAudioLine)
    })

    it('returns word icon for word processing types', () => {
      expect(getIconFromType('application/msword')).toBe(IconMsWordLine)
      expect(
        getIconFromType('application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
      ).toBe(IconMsWordLine)
      expect(getIconFromType('application/vnd.apple.pages')).toBe(IconMsWordLine)
    })

    it('returns powerpoint icon for presentation types', () => {
      expect(getIconFromType('application/vnd.ms-powerpoint')).toBe(IconMsPptLine)
      expect(
        getIconFromType(
          'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        ),
      ).toBe(IconMsPptLine)
      expect(getIconFromType('application/vnd.apple.keynote')).toBe(IconMsPptLine)
    })

    it('returns excel icon for spreadsheet types', () => {
      expect(getIconFromType('application/vnd.ms-excel')).toBe(IconMsExcelLine)
      expect(
        getIconFromType('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
      ).toBe(IconMsExcelLine)
      expect(getIconFromType('application/vnd.apple.numbers')).toBe(IconMsExcelLine)
    })

    it('returns pdf icon for pdf type', () => {
      expect(getIconFromType('application/pdf')).toBe(IconPdfLine)
    })

    it('returns default document icon for unknown types', () => {
      expect(getIconFromType('application/unknown')).toBe(IconDocumentLine)
      expect(getIconFromType('')).toBe(IconDocumentLine)
    })
  })

  describe('mediaPlayerURLFromFile', () => {
    it('uses only the attachment ID without forwarding a verifier', () => {
      expect(mediaPlayerURLFromFile({id: '123', type: 'video/mp4', url: 'https://example.org/video?verifier=secret'}))
        .toBe('/media_attachments_iframe/123?type=video&embedded=true')
    })

    it('uses local object IDs when no attachment ID is available', () => {
      expect(mediaPlayerURLFromFile({media_entry_id: 'm-recording', type: 'audio/webm'}))
        .toBe('/media_objects_iframe/m-recording?type=audio')
    })

    it('does not turn arbitrary URLs or paths into embeds', () => {
      expect(mediaPlayerURLFromFile({type: 'video/mp4', url: 'https://example.org/movie.mp4'})).toBeUndefined()
      expect(mediaPlayerURLFromFile({type: 'video/mp4', media_entry_id: '../private'})).toBeUndefined()
    })
  })
})
