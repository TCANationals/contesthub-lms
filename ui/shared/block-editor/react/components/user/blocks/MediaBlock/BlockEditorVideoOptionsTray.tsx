/*
 * Copyright (C) 2024 - present Instructure, Inc.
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

import React from 'react'
import {type Node} from '@craftjs/core'
import MediaOptionsTray from '@instructure/canvas-rce/es/rce/plugins/instructure_record/MediaOptionsTray/index'
import {type MediaBlockProps} from './types'
export default function BlockEditorVideoOptionsTray({
  open,
  node,
  setOpenTray,
  setProp,
}: {
  open: boolean
  node: Node
  setOpenTray: (args: boolean) => void
  setProp: (update: (props: MediaBlockProps) => void) => void
}) {
  const {title, attachmentId, width, height} = node.data.props as MediaBlockProps
  if (!open || !attachmentId) return null

  return (
    <MediaOptionsTray
      options={{attachmentId, titleText: title, appliedWidth: Number(width), appliedHeight: Number(height)}}
      onDismiss={() => setOpenTray(false)}
      onSave={({titleText, appliedWidth, appliedHeight}: {titleText: string; appliedWidth: number; appliedHeight: number}) => {
        setProp(props => {
          props.title = titleText
          props.width = String(appliedWidth)
          props.height = String(appliedHeight)
        })
        setOpenTray(false)
      }}
      forBlockEditor
    />
  )
}
