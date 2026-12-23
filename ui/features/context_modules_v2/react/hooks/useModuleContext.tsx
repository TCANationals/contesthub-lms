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

import {createContext, useContext, useState} from 'react'
import {
  ModuleCursorState,
  MenuItemActionState,
  PerModuleState,
} from '../utils/types'

const ContextModule = createContext<{
  courseId: string
  permissions: Record<string, boolean>
  teacherViewEnabled: boolean
  studentViewEnabled: boolean
  restrictQuantitativeData: boolean
  menuItemLoadingState: PerModuleState<MenuItemActionState>
  setMenuItemLoadingState: React.Dispatch<React.SetStateAction<PerModuleState<MenuItemActionState>>>
  moduleCursorState: ModuleCursorState
  setModuleCursorState: React.Dispatch<React.SetStateAction<ModuleCursorState>>
  modulesArePaginated: boolean
  pageSize: number
}>(
  {} as {
    courseId: string
    permissions: Record<string, boolean>
    teacherViewEnabled: boolean
    studentViewEnabled: boolean
    restrictQuantitativeData: boolean
    menuItemLoadingState: PerModuleState<MenuItemActionState>
    setMenuItemLoadingState: React.Dispatch<
      React.SetStateAction<PerModuleState<MenuItemActionState>>
    >
    moduleCursorState: ModuleCursorState
    setModuleCursorState: React.Dispatch<React.SetStateAction<ModuleCursorState>>
    modulesArePaginated: boolean
    pageSize: number
  },
)

export const ContextModuleProvider = ({
  children,
  courseId,
  permissions,
  teacherViewEnabled,
  studentViewEnabled,
  restrictQuantitativeData,
  modulesArePaginated,
  pageSize,
}: {
  children: React.ReactNode
  courseId: string
  permissions:
    | {
        readAsAdmin: boolean
        canAdd: boolean
        canEdit: boolean
        canDelete: boolean
        canView: boolean
        canViewUnpublished: boolean
        canDirectShare: boolean
      }
    | undefined
  teacherViewEnabled: boolean
  studentViewEnabled: boolean
  restrictQuantitativeData: boolean | undefined
  modulesArePaginated?: boolean
  pageSize?: number
}) => {
  const [menuItemLoadingState, setMenuItemLoadingState] = useState<
    PerModuleState<MenuItemActionState>
  >({})
  const [moduleCursorState, setModuleCursorState] = useState<ModuleCursorState>({})

  return (
    <ContextModule.Provider
      value={{
        courseId,
        permissions: permissions ?? {},
        teacherViewEnabled,
        studentViewEnabled,
        restrictQuantitativeData: restrictQuantitativeData ?? false,
        menuItemLoadingState,
        setMenuItemLoadingState,
        moduleCursorState,
        setModuleCursorState,
        modulesArePaginated: modulesArePaginated ?? false,
        pageSize: pageSize ?? 10,
      }}
    >
      {children}
    </ContextModule.Provider>
  )
}

export function useContextModule() {
  return useContext(ContextModule)
}

export const contextModuleDefaultProps = {
  courseId: '',
  permissions: {
    canAdd: true,
    canEdit: true,
    canDelete: true,
    canView: true,
    canViewUnpublished: true,
    canDirectShare: true,
    readAsAdmin: true,
    canManageSpeedGrader: true,
  },
  teacherViewEnabled: false,
  studentViewEnabled: false,
  restrictQuantitativeData: false,
  menuItemLoadingState: {},
  setMenuItemLoadingState: () => {},
  moduleCursorState: {},
  setModuleCursorState: () => {},
  modulesArePaginated: false,
  pageSize: 10,
}
