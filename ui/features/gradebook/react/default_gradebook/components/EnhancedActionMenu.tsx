/*
 * Copyright (C) 2021 - present Instructure, Inc.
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

import DateHelper from '@canvas/datetime/dateHelper'
import {useScope as createI18nScope} from '@canvas/i18n'
import * as tz from '@instructure/moment-utils'
import {Button} from '@instructure/ui-buttons'
import {
  IconArrowOpenDownLine,
  IconArrowOpenUpLine,
  IconGradebookExportLine,
  IconGradebookImportLine,
  IconKeyboardShortcutsLine,
} from '@instructure/ui-icons'
import {Menu} from '@instructure/ui-menu'
import {Text} from '@instructure/ui-text'
import {View} from '@instructure/ui-view'
import $ from 'jquery'
import PropTypes from 'prop-types'
import React, {useRef, useEffect, useState} from 'react'
import GradebookExportManager from '../../shared/GradebookExportManager'
import '@canvas/rails-flash-notifications'
import {assignLocation} from '@canvas/util/globalUtils'

const I18n = createI18nScope('gradebookActionMenu')

const {Item: MenuItem, Separator: MenuSeparator} = Menu as any

const {bool, func, shape, string} = PropTypes

export type EnhancedActionMenuProps = {
  attachment: any
  contextAllowsGradebookUploads: boolean
  currentUserId: string
  getAssignmentOrder: () => string[]
  getStudentOrder: () => string[]
  gradebookExportUrl: string
  gradebookImportUrl: string
  gradebookIsEditable: boolean
  gradingPeriodId: string
  lastExport: any
  showStudentFirstLastName: boolean
  updateExportState: (name?: string, val?: number) => void
  setExportManager: (val?: GradebookExportManager) => void
}

export default function EnhancedActionMenu(props: EnhancedActionMenuProps) {
  const [exportInProgress, setExportInProgress] = useState(false)
  const [previousExportState, setPreviousExportState] = useState<null | {
    label: string
    attachmentUrl: string
  }>(null)
  const exportManager = useRef<GradebookExportManager | null>(null)
  const [toggleExportMenu, setToggleExportMenu] = useState(false)
  const [openKeyboardShortcut, setOpenKeyboardShortcut] = useState(null)

  useEffect(() => {
    const questionMarkKeyDown = new KeyboardEvent('keydown', {keyCode: 191, shiftKey: true})
    // @ts-expect-error
    setOpenKeyboardShortcut(questionMarkKeyDown)

    const existingExport = getExistingExport()
    exportManager.current = new GradebookExportManager(
      props.gradebookExportUrl,
      props.currentUserId,
      existingExport,
      undefined,
      props.updateExportState,
    )
    if (props.setExportManager) {
      // Use setTimeout to ensure setState is called after component is mounted
      setTimeout(() => {
        props.setExportManager(exportManager.current || undefined)
      }, 0)
    }

    const {lastExport} = props
    if (
      lastExport &&
      lastExport.workflowState !== 'completed' &&
      lastExport.workflowState !== 'failed'
    ) {
      handleResumeExport()
    }
    return () => {
      if (exportManager.current) exportManager.current.clearMonitor()
    }
  }, []) // eslint-disable-line react-hooks/exhaustive-deps

  const getExistingExport = () => {
    if (!(props.lastExport && props.attachment)) return undefined
    if (!(props.lastExport.progressId && props.attachment.id)) return undefined

    return {
      progressId: props.lastExport.progressId,
      attachmentId: props.attachment.id,
      workflowState: props.lastExport.workflowState,
    }
  }

  const handleKeyboardShortcuts = () => {
    // @ts-expect-error
    document.dispatchEvent(openKeyboardShortcut)
  }

  // @ts-expect-error
  const handleExport = async currentView => {
    setExportInProgress(true)
    $.flashMessage(I18n.t('Gradebook export has started. This may take a few minutes.'))

    if (!exportManager.current) {
      throw new Error('exportManager not loaded')
    }

    try {
      const resolution = await exportManager.current.startExport(
        props.gradingPeriodId,
        props.getAssignmentOrder,
        props.showStudentFirstLastName,
        props.getStudentOrder,
        currentView,
      )
      return handleExportSuccess(resolution)
    } catch (reason) {
      return handleExportError(reason)
    }
  }

  const handleResumeExport = () => {
    new Promise((resolve, reject) => {
      exportManager.current?.monitorExport(resolve, reject)
    })
      .then(resolution => handleExportSuccess(resolution))
      .catch(error => handleExportError(error))
  }

  // @ts-expect-error
  const handleExportSuccess = resolution => {
    setExportInProgress(false)

    if (!resolution) {
      return
    }

    const attachmentUrl = resolution.attachmentUrl
    const updatedAt = new Date(resolution.updatedAt)

    const previousExportValue = {
      label: `${I18n.t('Previous Export')} (${DateHelper.formatDatetimeForDisplay(updatedAt)})`,
      attachmentUrl,
    }

    setPreviousExportState(previousExportValue)

    // Since we're still on the page, let's automatically download the CSV for them as well
    assignLocation(attachmentUrl)

    handleUpdateExportState(undefined, undefined)
    $.flashMessage(I18n.t('Gradebook export has completed'))
  }

  // @ts-expect-error
  const handleExportError = error => {
    setExportInProgress(false)

    $.flashError(I18n.t('Gradebook Export Failed: %{error}', {error}))
  }

  const handleUpdateExportState = (name?: string, value?: number) => {
    setTimeout(() => {
      if (props.updateExportState) {
        props.updateExportState(name, value)
      }
    }, 3500)
  }

  const handleImport = () => {
    assignLocation(props.gradebookImportUrl)
  }

  const disableImports = () => {
    return !(props.gradebookIsEditable && props.contextAllowsGradebookUploads)
  }

  const lastExportFromProps = () => {
    if (!(props.lastExport && props.lastExport.workflowState === 'completed')) return undefined

    return props.lastExport
  }

  const lastExportFromState = () => {
    if (exportInProgress || !previousExportState) return undefined

    return previousExportState
  }

  const getPreviousExport = () => {
    const completedExportFromState = lastExportFromState()

    if (completedExportFromState) return completedExportFromState

    const completedLastExport = lastExportFromProps()
    const attachment = completedLastExport && props.attachment

    if (!completedLastExport || !attachment) return undefined

    const createdAt = tz.parse(attachment.createdAt)

    return {
      label: `${I18n.t('Previous Export')} (${DateHelper.formatDatetimeForDisplay(createdAt)})`,
      attachmentUrl: attachment.downloadUrl,
    }
  }

  const renderPreviousExports = () => {
    const previousExport = getPreviousExport()

    if (!previousExport) return ''

    const lastExportDescription = previousExport.label
    const downloadFrdUrl = previousExport.attachmentUrl

    const previousMenu = (
      <MenuItem
        key="previousExport"
        onSelect={() => {
          assignLocation(downloadFrdUrl)
        }}
      >
        <span data-menu-id="previous-export">{lastExportDescription}</span>
      </MenuItem>
    )

    return [<MenuSeparator key="previousExportSeparator" />, previousMenu]
  }

  const handleRenderArrowIconExportMenu = () => {
    setToggleExportMenu(!toggleExportMenu)
  }

  return (
    <>
      {/* EVAL-3711 Remove Evaluate ICE feature flag */}
      {window.ENV.FEATURES?.instui_nav && !ENV.disable_keyboard_shortcuts && (
        <Button
          data-testid="keyboard-shortcuts"
          margin="0 small 0 0"
          onClick={handleKeyboardShortcuts}
          // @ts-expect-error
          renderIcon={IconKeyboardShortcutsLine}
        />
      )}
      <Button
        id="import_btn" // EVAL-4230
        color="secondary"
        margin="0 small 0 0"
        // @ts-expect-error
        renderIcon={IconGradebookImportLine}
        interaction={disableImports() ? 'disabled' : undefined}
        onClick={handleImport}
      >
        <span data-menu-id="import">{I18n.t('Import')}</span>
      </Button>

      <Menu
        id="export_btn" // EVAL-4231
        trigger={
          // @ts-expect-error
          <Button color="secondary" margin="0 small 0 0" renderIcon={IconGradebookExportLine}>
            <View margin="0 x-small 0 0" data-menu-id="export-dropdown" as="span">
              <Text weight="normal" fontStyle="normal" size="medium" color="primary">
                {I18n.t('Export')}
              </Text>
            </View>
            {toggleExportMenu ? <IconArrowOpenUpLine /> : <IconArrowOpenDownLine />}
          </Button>
        }
        onToggle={handleRenderArrowIconExportMenu}
      >
        <MenuItem
          disabled={exportInProgress}
          onSelect={() => {
            handleExport(true)
          }}
        >
          <span data-menu-id="export">
            {exportInProgress
              ? I18n.t('Export in progress')
              : I18n.t('Export Current Gradebook View')}
          </span>
        </MenuItem>

        <MenuItem
          disabled={exportInProgress}
          onSelect={() => {
            handleExport(false)
          }}
        >
          <span data-menu-id="export-all">
            {exportInProgress ? I18n.t('Export in progress') : I18n.t('Export Entire Gradebook')}
          </span>
        </MenuItem>

        {[...renderPreviousExports()]}
      </Menu>
    </>
  )
}

EnhancedActionMenu.propTypes = {
  gradebookIsEditable: bool.isRequired,
  contextAllowsGradebookUploads: bool.isRequired,
  getAssignmentOrder: func.isRequired,
  getStudentOrder: func.isRequired,
  gradebookImportUrl: string.isRequired,

  currentUserId: string.isRequired,
  gradebookExportUrl: string.isRequired,

  lastExport: shape({
    progressId: string.isRequired,
    workflowState: string.isRequired,
  }),

  attachment: shape({
    id: string.isRequired,
    downloadUrl: string.isRequired,
    updatedAt: string.isRequired,
    createdAt: string.isRequired,
  }),

  gradingPeriodId: string.isRequired,
  showStudentFirstLastName: bool,
  updateExportState: PropTypes.func,
  setExportManager: PropTypes.func,
}

EnhancedActionMenu.defaultProps = {
  lastExport: undefined,
  attachment: undefined,
  showStudentFirstLastName: false,
}
