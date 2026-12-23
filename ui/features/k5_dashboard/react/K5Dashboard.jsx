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

import {showFlashError} from '@canvas/alerts'
import {CardDashboardLoader} from '@canvas/dashboard-card'
import {useFetchDashboardCards} from '@canvas/dashboard-card/dashboardCardQueries'
import {handleDashboardCardError} from '@canvas/dashboard-card/util/dashboardUtils'
import {useScope as createI18nScope} from '@canvas/i18n'
import K5Tabs, {scrollElementIntoViewIfCoveredByHeader} from '@canvas/k5/react/K5Tabs'
import ResourcesPage from '@canvas/k5/react/ResourcesPage'
import useTabState from '@canvas/k5/react/hooks/useTabState'
import {
  TAB_IDS,
  saveElementaryDashboardPreference,
} from '@canvas/k5/react/utils'
import responsiviser from '@canvas/util/responsiviser'
import {reloadWindow} from '@canvas/util/globalUtils'
import {IconButton} from '@instructure/ui-buttons'
import {Flex} from '@instructure/ui-flex'
import {Heading} from '@instructure/ui-heading'
import {
  IconBankLine,
  IconHomeLine,
  IconMoreLine,
  IconStarLightLine,
} from '@instructure/ui-icons'
import {Menu} from '@instructure/ui-menu'
import {View} from '@instructure/ui-view'
import PropTypes from 'prop-types'
import React, {useEffect, useState} from 'react'
import {GradesPage} from './GradesPage'
import HomeroomPage from './HomeroomPage'

const I18n = createI18nScope('k5_dashboard')

const DASHBOARD_TABS = [
  {
    id: TAB_IDS.HOMEROOM,
    icon: IconHomeLine,
    label: I18n.t('Homeroom'),
  },
  {
    id: TAB_IDS.GRADES,
    icon: IconStarLightLine,
    label: I18n.t('Grades'),
  },
  {
    id: TAB_IDS.RESOURCES,
    icon: IconBankLine,
    label: I18n.t('Resources'),
  },
]

const K5DashboardOptionsMenu = ({onDisableK5Dashboard}) => {
  return (
    <Menu
      trigger={
        <IconButton
          renderIcon={IconMoreLine}
          withBackground={false}
          withBorder={false}
          data-testid="k5-dashboard-options"
          screenReaderLabel={I18n.t('Dashboard Options')}
        />
      }
    >
      <Menu.Group
        label={I18n.t('Dashboard View')}
        onSelect={onDisableK5Dashboard}
        selected={['elementary']}
      >
        <Menu.Item value="classic">{I18n.t('Classic View')}</Menu.Item>
        <Menu.Item value="elementary">{I18n.t('Homeroom View')}</Menu.Item>
      </Menu.Group>
    </Menu>
  )
}

const toRenderTabs = (currentUserRoles, hideGradesTabForStudents) => {
  const roles = new Set(currentUserRoles)

  const isTeacher = roles.has('teacher')
  const isAdmin = roles.has('admin')
  const isStudent = roles.has('student')

  const canSeeGrades = isTeacher || isAdmin || (isStudent && !hideGradesTabForStudents)

  return DASHBOARD_TABS.filter(({id}) => {
    switch (id) {
      case TAB_IDS.GRADES:
        return canSeeGrades
      default:
        return true
    }
  })
}

const K5Dashboard = ({
  createPermission,
  restrictCourseCreation,
  viewableAccountIds,
  currentUser,
  currentUserRoles,
  defaultTab = TAB_IDS.HOMEROOM,
  responsiveSize = 'large',
  hideGradesTabForStudents = false,
}) => {
  const availableTabs = toRenderTabs(currentUserRoles, hideGradesTabForStudents)
  const {currentTab, handleTabChange} = useTabState(defaultTab, availableTabs)
  const [cards, setCards] = useState(null)
  const [cardsSettled, setCardsSettled] = useState(false)
  const [tabsRef, setTabsRef] = useState(null)
  const canDisableElementaryDashboard = currentUserRoles.some(r => ['admin', 'teacher'].includes(r))

  const loadCardDashboardCallBack = (dc, cardsFinishedLoading) => {
    const activeCards = dc.filter(({enrollmentState}) => enrollmentState !== 'invited')
    setCards(activeCards)
    if (cardsFinishedLoading) {
      setCardsSettled(true)
    }
  }

  useEffect(() => {
    if (!ENV?.FEATURES?.dashboard_graphql_integration) {
      const dcl = new CardDashboardLoader()
      dcl.loadCardDashboard(loadCardDashboardCallBack)
    }
  }, [])

  const {
    data: dashCardData,
    isSuccess: dashCardSuccess,
    isError: isDashCardError,
    error: dashCardError,
  } = useFetchDashboardCards(currentUser.id)

  useEffect(() => {
    if (dashCardSuccess && dashCardData) {
      try {
        loadCardDashboardCallBack(dashCardData, true)
      } catch (err) {
        handleDashboardCardError(err)
      }
    } else if (isDashCardError) {
      handleDashboardCardError(dashCardError)
    }
  }, [dashCardSuccess, dashCardData, dashCardError, isDashCardError])

  const handleDisableK5Dashboard = (e, [newView]) => {
    if (newView === 'classic') {
      saveElementaryDashboardPreference(true)
        .then(() => reloadWindow())
        .catch(showFlashError(I18n.t('Failed to opt-out of the Canvas for Elementary dashboard')))
    }
  }

  const renderDashboardHeader = sticky => {
  const showingAdditionalOptions = canDisableElementaryDashboard
    const additionalOptions = (
      <>
        {canDisableElementaryDashboard && (
          <Flex.Item>
            <K5DashboardOptionsMenu onDisableK5Dashboard={handleDisableK5Dashboard} />
          </Flex.Item>
        )}
      </>
    )
    const welcomeMessage = I18n.t('Welcome, %{name}!', {name: currentUser.display_name})
    return (
      <View as="div" margin={`medium 0 ${sticky && showingAdditionalOptions ? '0' : 'small'} 0`}>
        <Flex alignItems="center">
          <Flex.Item shouldGrow={true} shouldShrink={true} margin="0 small 0 0">
            <Heading
              as="span"
              level={sticky ? 'h2' : 'h1'}
            >
              {welcomeMessage}
            </Heading>
          </Flex.Item>
        {additionalOptions}
        </Flex>
      </View>
    )
  }

  return (
    <>
      <Flex as="section" alignItems="start">
        <Flex.Item
          shouldGrow={true}
          shouldShrink={true}
          padding="x-small medium medium medium"
          onFocus={scrollElementIntoViewIfCoveredByHeader(tabsRef)}
        >
            {currentTab && (
              <K5Tabs
                currentTab={currentTab}
                onTabChange={handleTabChange}
                tabs={availableTabs}
                tabsRef={setTabsRef}
              >
                {renderDashboardHeader}
              </K5Tabs>
            )}
            <HomeroomPage
              cards={cards}
              createPermission={createPermission}
              restrictCourseCreation={restrictCourseCreation}
              viewableAccountIds={viewableAccountIds}
              visible={currentTab === TAB_IDS.HOMEROOM}
              loadingCards={!cardsSettled}
            />
            <GradesPage
              visible={currentTab === TAB_IDS.GRADES}
              currentUserRoles={currentUserRoles}
            />
            {cards && (
              <ResourcesPage
                cards={cards}
                cardsSettled={cardsSettled}
                visible={currentTab === TAB_IDS.RESOURCES}
                showStaff={true}
                isSingleCourse={false}
              />
            )}
        </Flex.Item>
      </Flex>
    </>
  )
}

K5Dashboard.displayName = 'K5Dashboard'
K5Dashboard.propTypes = {
  createPermission: PropTypes.oneOf(['admin', 'teacher', 'student', 'no_enrollments']),
  restrictCourseCreation: PropTypes.bool.isRequired,
  viewableAccountIds: PropTypes.arrayOf(PropTypes.string),
  currentUser: PropTypes.shape({
    id: PropTypes.string,
    display_name: PropTypes.string,
    avatar_image_url: PropTypes.string,
  }).isRequired,
  currentUserRoles: PropTypes.arrayOf(PropTypes.string).isRequired,
  defaultTab: PropTypes.string,
  responsiveSize: PropTypes.string,
  hideGradesTabForStudents: PropTypes.bool,
}

export default responsiviser()(K5Dashboard)
