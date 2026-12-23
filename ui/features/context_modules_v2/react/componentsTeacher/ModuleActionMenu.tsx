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

import React, {useCallback} from 'react'
import {Flex} from '@instructure/ui-flex'
import {IconButton} from '@instructure/ui-buttons'
import {queryClient} from '@canvas/query'
import {useModules} from '../hooks/queries/useModules'
import {Menu} from '@instructure/ui-menu'
import {
  IconMoreLine,
  IconEditLine,
  IconMoveDownLine,
  IconUpdownLine,
  IconPermissionsSolid,
  IconTrashLine,
  IconCopySolid,
  IconDuplicateLine,
} from '@instructure/ui-icons'
import {
  handleDelete,
  handleDuplicate,
  handleCopyTo,
} from '../handlers/moduleActionHandlers'
import {handleOpeningModuleUpdateTray} from '../handlers/modulePageActionHandlers'
import {useScope as createI18nScope} from '@canvas/i18n'
import {useContextModule} from '../hooks/useModuleContext'
import {ModuleAction} from '../utils/types'
import {useModuleItems} from '../hooks/queries/useModuleItems'
import {dispatchCommandEvent} from '../handlers/dispatchCommandEvent'
import {MOVE_MODULE, MOVE_MODULE_CONTENTS} from '../utils/constants'

const I18n = createI18nScope('context_modules_v2')

export interface ModuleActionMenuProps {
  expanded: boolean
  isMenuOpen: boolean
  setIsMenuOpen: React.Dispatch<React.SetStateAction<boolean>>
  id: string
  name: string
  setIsDirectShareCourseOpen: React.Dispatch<React.SetStateAction<boolean>>
  setModuleAction?: React.Dispatch<React.SetStateAction<ModuleAction | null>>
  setIsManageModuleContentTrayOpen?: React.Dispatch<React.SetStateAction<boolean>>
  setSourceModule?: React.Dispatch<React.SetStateAction<{id: string; title: string} | null>>
}

const ModuleActionMenu: React.FC<ModuleActionMenuProps> = ({
  expanded,
  isMenuOpen,
  setIsMenuOpen,
  id,
  name,
  setIsDirectShareCourseOpen,
  setModuleAction,
  setIsManageModuleContentTrayOpen,
  setSourceModule,
}) => {
  const {courseId, permissions} = useContextModule()
  const {data, isLoading, isError} = useModules(courseId)

  const {data: moduleItems} = useModuleItems(id, null, expanded || isMenuOpen)

  const handleEditRef = useCallback(() => {
    dispatchCommandEvent({action: 'edit', courseId, moduleId: id})
  }, [courseId, id])

  const handleMoveContentsRef = useCallback(() => {
    if (!data || !setModuleAction || !setIsManageModuleContentTrayOpen) return

    if (setSourceModule) {
      setSourceModule({id, title: name})
    }

    setModuleAction(MOVE_MODULE_CONTENTS)
    setIsManageModuleContentTrayOpen(true)
    setIsMenuOpen(false)
  }, [
    data,
    id,
    name,
    setModuleAction,
    setIsManageModuleContentTrayOpen,
    setIsMenuOpen,
    setSourceModule,
  ])

  const handleMoveModuleRef = useCallback(() => {
    if (!data || !setModuleAction || !setIsManageModuleContentTrayOpen) return

    if (setSourceModule) {
      setSourceModule({id, title: name})
    }

    setModuleAction(MOVE_MODULE)
    setIsManageModuleContentTrayOpen(true)
    setIsMenuOpen(false)
  }, [
    data,
    id,
    name,
    setModuleAction,
    setIsManageModuleContentTrayOpen,
    setIsMenuOpen,
    setSourceModule,
  ])

  const handleAssignToRef = useCallback(() => {
    handleOpeningModuleUpdateTray(data, courseId, id, name, 'assign-to', moduleItems?.moduleItems)
  }, [data, courseId, id, name, moduleItems])

  const handleDeleteRef = useCallback(() => {
    handleDelete(id, name, queryClient, courseId, setIsMenuOpen)
  }, [id, name, courseId, setIsMenuOpen])

  const handleDuplicateRef = useCallback(() => {
    handleDuplicate(id, name, queryClient, courseId, setIsMenuOpen)
  }, [id, name, courseId, setIsMenuOpen])

  const handleCopyToRef = useCallback(() => {
    handleCopyTo(setIsDirectShareCourseOpen)
  }, [setIsDirectShareCourseOpen])

  const canDuplicate =
    moduleItems?.moduleItems.every(item => item.content?.canDuplicate) && expanded

  const canMoveModuleContent =
    (data?.pages[0].modules?.length ?? 0) > 1 && (moduleItems?.moduleItems?.length ?? 0) > 0

  return (
    <Menu
      onToggle={isOpen => setIsMenuOpen(isOpen)}
      open={isMenuOpen}
      trigger={
        <IconButton
          screenReaderLabel={I18n.t('Module Options')}
          data-testid={`module-action-menu_${id}`}
          renderIcon={IconMoreLine}
          withBackground={false}
          withBorder={false}
          size="small"
          disabled={isLoading || isError}
        />
      }
    >
      {permissions?.canEdit && (
        <Menu.Item onClick={handleEditRef}>
          <Flex>
            <Flex.Item>
              <IconEditLine />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Edit')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
      {permissions?.canEdit && canMoveModuleContent && (
        <Menu.Item onClick={handleMoveContentsRef}>
          <Flex>
            <Flex.Item>
              <IconMoveDownLine />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Move Contents...')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
      {permissions?.canEdit && (
        <Menu.Item onClick={handleMoveModuleRef}>
          <Flex>
            <Flex.Item>
              <IconUpdownLine />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Move Module...')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
      {permissions?.canEdit && (
        <Menu.Item onClick={handleAssignToRef}>
          <Flex>
            <Flex.Item>
              <IconPermissionsSolid />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Assign To...')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
      {permissions?.canDelete && (
        <Menu.Item data-testid={`module-action-menu_${id}-deletion`} onClick={handleDeleteRef}>
          <Flex>
            <Flex.Item>
              <IconTrashLine />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Delete')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
      {permissions?.canAdd && canDuplicate && (
        <Menu.Item onClick={handleDuplicateRef}>
          <Flex>
            <Flex.Item>
              <IconDuplicateLine />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Duplicate')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
      {permissions?.canDirectShare && (
        <Menu.Item data-testid={`module-action-menu_${id}-copy`} onClick={handleCopyToRef}>
          <Flex>
            <Flex.Item>
              <IconCopySolid />
            </Flex.Item>
            <Flex.Item margin="0 0 0 x-small">{I18n.t('Copy To...')}</Flex.Item>
          </Flex>
        </Menu.Item>
      )}
    </Menu>
  )
}

export default ModuleActionMenu
