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

import {useScope as createI18nScope} from '@canvas/i18n'
import PropTypes from 'prop-types'
import React, {forwardRef, useEffect, useLayoutEffect, useRef, useState} from 'react'

import {AccessibleContent} from '@instructure/ui-a11y-content'
import {Button} from '@instructure/ui-buttons'
import {Flex} from '@instructure/ui-flex'
import {Heading} from '@instructure/ui-heading'
import {
  IconAddLine,
  IconBankLine,
  IconEditSolid,
  IconGroupLine,
  IconHomeLine,
  IconModuleLine,
  IconStarLightLine,
  IconStudentViewLine,
  IconXLine,
} from '@instructure/ui-icons'
import {Spinner} from '@instructure/ui-spinner'
import {Text} from '@instructure/ui-text'
import {TruncateText} from '@instructure/ui-truncate-text'
import {View} from '@instructure/ui-view'

import {showFlashError} from '@canvas/alerts'
import {InstUIModal as Modal} from '@canvas/instui-bindings'
import GroupsPage from '@canvas/k5/react/GroupsPage'
import K5Tabs, {scrollElementIntoViewIfCoveredByHeader} from '@canvas/k5/react/K5Tabs'
import ResourcesPage from '@canvas/k5/react/ResourcesPage'
import useTabState from '@canvas/k5/react/hooks/useTabState'
import {
  DEFAULT_COURSE_COLOR,
  MOBILE_NAV_BREAKPOINT_PX,
  TAB_IDS,
  dropCourse,
} from '@canvas/k5/react/utils'
import {reloadWindow} from '@canvas/util/globalUtils'
import EmptyCourse from './EmptyCourse'
import EmptyHome from './EmptyHome'
import EmptyModules from './EmptyModules'
import {GradesPage} from './GradesPage'
import OverviewPage from './OverviewPage'

const I18n = createI18nScope('k5_course')

const HERO_ASPECT_RATIO = 5
const HERO_STICKY_HEIGHT_PX = 64
const STICKY_HERO_CUTOFF_BUFFER_PX = 80

const COURSE_TABS = [
  {
    id: TAB_IDS.HOME,
    icon: IconHomeLine,
    label: I18n.t('Home'),
  },
  {
    id: TAB_IDS.MODULES,
    icon: IconModuleLine,
    label: I18n.t('Modules'),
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
  {
    id: TAB_IDS.GROUPS,
    icon: IconGroupLine,
    label: I18n.t('Groups'),
  },
]

// Translates server-side tab IDs to their associated frontend IDs
const translateTabId = id => {
  if (id === '19') return null
  if (id === '10') return TAB_IDS.MODULES
  if (id === '7') return TAB_IDS.GROUPS
  if (id === '5') return TAB_IDS.GRADES
  if (String(id).startsWith('nav_menu_link_')) return TAB_IDS.RESOURCES
  return TAB_IDS.HOME
}

const toRenderTabs = (tabs, hasSyllabusBody) => {
  const activeTabs = tabs.reduce((acc, {id, hidden}) => {
    if (hidden) return acc
    const renderId = translateTabId(id)
    const renderTab = COURSE_TABS.find(tab => tab.id === renderId)
    if (renderTab && !acc.some(tab => tab.id === renderId)) {
      acc.push(renderTab)
    }
    return acc
  }, [])
  if (hasSyllabusBody && !activeTabs.some(tab => tab.id === TAB_IDS.RESOURCES)) {
    activeTabs.push(COURSE_TABS.find(tab => tab.id === TAB_IDS.RESOURCES))
  }

  return activeTabs
}

const getWindowSize = () => ({
  width: window.innerWidth,
  height: window.innerHeight,
})

const ConfirmDropModal = ({isModalOpen, closeModal, courseName, dropLink}) => {
  const [isPosting, setPosting] = useState(false)
  const handleConfirm = () => {
    setPosting(true)
    dropCourse(dropLink)
      .then(() => {
        closeModal()
        reloadWindow()
      })
      .catch(err => showFlashError(I18n.t('Unable to drop the subject'))(err))
      .finally(() => setPosting(false))
  }

  return (
    <Modal
      label={I18n.t('Drop %{courseName}', {courseName})}
      open={isModalOpen}
      size="small"
      onDismiss={closeModal}
    >
      <Modal.Body>
        {isPosting ? (
          <View as="div" textAlign="center" margin="medium 0">
            <Spinner renderTitle={I18n.t('Dropping subject')} />
          </View>
        ) : (
          <>
            <Heading as="h3" margin="0 0 small">
              {I18n.t('Confirm Unenrollment')}
            </Heading>
            <Text>
              {I18n.t(
                'Are you sure you want to unenroll in this subject?  You will no longer be able to see the subject roster or communicate directly with the teachers, and you will no longer see subject events in your stream and as notifications.',
              )}
            </Text>
          </>
        )}
      </Modal.Body>
      <Modal.Footer>
        <Button
          color="secondary"
          onClick={closeModal}
          interaction={!isPosting ? 'enabled' : 'disabled'}
        >
          {I18n.t('Cancel')}
        </Button>
        &nbsp;
        <Button
          color="primary"
          onClick={handleConfirm}
          interaction={!isPosting ? 'enabled' : 'disabled'}
        >
          {I18n.t('Drop this Subject')}
        </Button>
      </Modal.Footer>
    </Modal>
  )
}

ConfirmDropModal.propTypes = {
  isModalOpen: PropTypes.bool.isRequired,
  closeModal: PropTypes.func.isRequired,
  courseName: PropTypes.string.isRequired,
  dropLink: PropTypes.string.isRequired,
}

export const CourseHeaderHero = forwardRef(
  (
    {
      backgroundColor,
      height,
      name,
      image,
      selfEnrollment,
      showingMobileNav,
      shouldShrink,
    },
    ref,
  ) => {
    const [isModalOpen, setModalOpen] = useState(false)
    const possiblyTruncatedName = shouldShrink ? <TruncateText>{name}</TruncateText> : name
    return (
      <div
        id="k5-course-header-hero"
        style={{
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'flex-end',
          backgroundColor: !image && backgroundColor,
          backgroundImage: image && `url(${image})`,
          backgroundSize: 'cover',
          backgroundPosition: 'center center',
          backgroundRepeat: 'no-repeat',
          borderRadius: '8px',
          height: `${height}px`,
          width: '100%',
          marginBottom: '1rem',
          overflowY: 'hidden',
        }}
        data-testid="k5-course-header-hero"
        ref={ref}
      >
        {(!showingMobileNav || selfEnrollment?.option) && (
          <div
            style={{
              background: 'linear-gradient(90deg, rgba(0, 0, 0, 0.7), transparent)',
              height: shouldShrink ? `${HERO_STICKY_HEIGHT_PX}px` : undefined,
              maxHeight: shouldShrink ? undefined : `${height}px`,
            }}
          >
            <Flex alignItems="center" padding="small medium" height="100%">
              {!showingMobileNav && (
                <Flex.Item shouldGrow={true} shouldShrink={true} margin="0 small 0 0">
                  <Heading as="h1" color="primary-inverse">
                    {possiblyTruncatedName}
                  </Heading>
                </Flex.Item>
              )}
              <Flex.Item>
                {selfEnrollment?.option === 'enroll' && (
                  <Button color="primary" renderIcon={IconAddLine} href={selfEnrollment.url}>
                    {I18n.t('Join this Subject')}
                  </Button>
                )}
                {selfEnrollment?.option === 'unenroll' && (
                  <>
                    <Button renderIcon={IconXLine} onClick={() => setModalOpen(true)}>
                      {I18n.t('Drop this Subject')}
                    </Button>
                    <ConfirmDropModal
                      isModalOpen={isModalOpen}
                      closeModal={() => setModalOpen(false)}
                      courseName={name}
                      dropLink={selfEnrollment.url}
                    />
                  </>
                )}
              </Flex.Item>
            </Flex>
          </div>
        )}
      </div>
    )
  },
)

CourseHeaderHero.propTypes = {
  backgroundColor: PropTypes.string.isRequired,
  name: PropTypes.string.isRequired,
  height: PropTypes.number.isRequired,
  image: PropTypes.string,
  selfEnrollment: PropTypes.object,
  showingMobileNav: PropTypes.bool.isRequired,
  shouldShrink: PropTypes.bool.isRequired,
}

export const CourseHeaderOptions = forwardRef(
  (
    {
      settingsPath,
      showStudentView,
      studentViewPath,
      canReadAsAdmin,
      courseContext,
      showingMobileNav,
    },
    ref,
  ) => {
    const ManageButton = () => {
      const buttonProps = {
        id: 'manage-subject-btn',
        'data-testid': 'manage-button',
        href: settingsPath,
        renderIcon: <IconEditSolid />,
      }
      const altText = I18n.t('Manage Subject: %{courseContext}', {courseContext})
      return (
        <Button {...buttonProps}>
          <AccessibleContent alt={altText}>{I18n.t('Manage Subject')}</AccessibleContent>
        </Button>
      )
    }

    const StudentViewButton = () => (
      <Button
        id="student-view-btn"
        href={studentViewPath}
        data-method="post"
        renderIcon={<IconStudentViewLine />}
        margin="0 0 0 x-small"
        data-testid="student-view-btn"
      >
        {I18n.t('View as Student')}
      </Button>
    )

    const showManageButton = canReadAsAdmin
    const showStudentViewButton = showStudentView && !showingMobileNav
    return showManageButton || showStudentViewButton ? (
      <div ref={ref}>
        <View
          id="k5-course-header-options"
          as="section"
          borderWidth="0 0 small 0"
          padding="0 0 medium 0"
          margin="0 0 medium 0"
        >
          <Flex alignItems="center" justifyItems="space-between">
            <Flex.Item>{showManageButton && <ManageButton />}</Flex.Item>
            <Flex.Item textAlign="end" shouldGrow={true}>
              {showStudentViewButton && <StudentViewButton />}
            </Flex.Item>
          </Flex>
        </View>
      </div>
    ) : null
  },
)

CourseHeaderOptions.propTypes = {
  settingsPath: PropTypes.string.isRequired,
  showStudentView: PropTypes.bool.isRequired,
  studentViewPath: PropTypes.string.isRequired,
  canReadAsAdmin: PropTypes.bool.isRequired,
  courseContext: PropTypes.string.isRequired,
  showingMobileNav: PropTypes.bool.isRequired,
}

export function K5Course({
  bannerImageUrl,
  cardImageUrl,
  color,
  courseOverview,
  defaultTab,
  id,
  name,
  canManage = false,
  canManageGroups,
  canReadAsAdmin,
  hideFinalGrades,
  currentUser,
  userIsStudent,
  showStudentView,
  studentViewPath,
  tabs,
  settingsPath,
  groupsPath,
  pagesPath,
  hasWikiPages,
  hasSyllabusBody,
  selfEnrollment,
  tabContentOnly,
  gradingScheme,
  pointsBasedGradingScheme,
  restrictQuantitativeData,
  scalingFactor,
}) {

  const renderTabs = toRenderTabs(tabs, hasSyllabusBody)
  const customLinks = tabs
    .filter(tab => String(tab.id).startsWith('nav_menu_link_') && !tab.hidden)
    .map(tab => ({
      id: tab.id,
      label: tab.label,
      url: Array.isArray(tab.args) ? tab.args[0] : null,
    }))
    .filter(link => link.url && /^https?:\/\//i.test(link.url))
  const {activeTab, currentTab, handleTabChange} = useTabState(defaultTab, renderTabs)
  const [tabsRef, setTabsRef] = useState(null)
  /* Rails renders the modules partial into #k5-modules-container. After the first render, we hide that div and
     move it into the main <View> of K5Course so the sticky tabs stick. Then show/hide it (if there's at least one
     module) based off currentTab */
  const modulesRef = useRef(null)
  const contentRef = useRef(null)
  const headerRef = useRef(null)
  const headerOptionsRef = useRef(null)
  const tabsPaddingRef = useRef(null)
  const [modulesExist, setModulesExist] = useState(true)
  const [windowSize, setWindowSize] = useState(() => getWindowSize())
  const showingMobileNav = windowSize.width < MOBILE_NAV_BREAKPOINT_PX
  useEffect(() => {
    modulesRef.current = document.getElementById('k5-modules-container')
    contentRef.current.appendChild(modulesRef.current)
    setModulesExist(document.getElementById('context_modules').childElementCount > 0)
  }, [])

  useEffect(() => {
    if (modulesRef.current) {
      modulesRef.current.style.display =
        currentTab === TAB_IDS.MODULES && (modulesExist || canManage) ? 'block' : 'none'
    }
    // Rails only takes care of the url without the hash in the request.referer, so to keep the navigation after loading or leaving
    // the student view mode, we need to add the tab hash portion to the links href to the maintain the navigation after redirections
    const resetStudentBtn = document.querySelector('a.leave_student_view[data-method="delete"]')
    const leaveStudentModeBtn = document.querySelector('a.reset_test_student[data-method="delete"]')
    if (resetStudentBtn) {
      resetStudentBtn.href = addCurrentTabSegment(resetStudentBtn.href)
    }
    if (leaveStudentModeBtn) {
      leaveStudentModeBtn.href = addCurrentTabSegment(leaveStudentModeBtn.href)
    }
  }, [currentTab, modulesExist, canManage])

  useLayoutEffect(() => {
    function updateWindowSize() {
      setWindowSize(getWindowSize())
    }
    window.addEventListener('resize', updateWindowSize)
    return () => window.removeEventListener('resize', updateWindowSize)
  }, [])

  const addCurrentTabSegment = url => {
    const currentTabUrlSegment = window.location.hash
    const baseUrl = url.split('#')[0]
    return baseUrl + currentTabUrlSegment
  }

  const courseHeader = sticky => {
    // Height of the header options (manage, student view) - may be 0 for some users
    const headerOptionsHeight =
      headerOptionsRef.current?.getBoundingClientRect().bottom + window.scrollY || 0
    // If we don't have a ref to the header's width yet, use viewport width as a best guess
    const headerHeight = (headerRef.current?.offsetWidth || windowSize.width) / HERO_ASPECT_RATIO
    if (tabsRef && !tabsPaddingRef.current) {
      tabsPaddingRef.current =
        tabsRef.getBoundingClientRect().bottom - headerHeight - headerOptionsHeight
    }
    // This is the vertical px by which the header will shrink when sticky
    const headerShrinkDiff = headerRef.current
      ? headerHeight - HERO_STICKY_HEIGHT_PX + headerOptionsHeight
      : 0
    // This is the vertical px by which the content overflows the viewport
    const contentScrollOverflow = document.body.scrollHeight - windowSize.height
    // If the window height is smaller than the height of the header, flickering and weird
    // sticky behavior occurs. This is a hack to force the header to shrink when we get
    // somewhat close to that size
    const isWindowTooSmall = tabsPaddingRef.current
      ? windowSize.height <
        tabsPaddingRef.current + headerHeight + headerOptionsHeight + STICKY_HERO_CUTOFF_BUFFER_PX
      : false
    // Make sure that there is more vertical scroll overflow height than the header will
    // lose when transitioning to a sticky state. Otherwise the header will flicker rapidly
    // between sticky and non-sticky states.
    const shouldShrink =
      (sticky && activeTab.current === currentTab && contentScrollOverflow > headerShrinkDiff) ||
      isWindowTooSmall
    return (
      <View id="k5-course-header" as="div" padding={sticky && shouldShrink ? 'medium 0 0 0' : '0'}>
        <CourseHeaderHero
          name={name}
          image={bannerImageUrl || cardImageUrl}
          backgroundColor={color || DEFAULT_COURSE_COLOR}
          height={shouldShrink ? HERO_STICKY_HEIGHT_PX : headerHeight}
          selfEnrollment={selfEnrollment}
          showingMobileNav={showingMobileNav}
          ref={headerRef}
          shouldShrink={shouldShrink}
        />
      </View>
    )
  }

  // Only render the K5Tabs component if we actually have any visible tabs
  const courseTabs = renderTabs?.length ? (
    <K5Tabs
      currentTab={currentTab}
      onTabChange={handleTabChange}
      tabs={renderTabs}
      tabsRef={setTabsRef}
      courseContext={name}
    >
      {sticky => courseHeader(sticky)}
    </K5Tabs>
  ) : (
    courseHeader()
  )

  return (
    <View
      as="section"
      data-testid="main-content"
      elementRef={e => (contentRef.current = e)}
      onFocus={scrollElementIntoViewIfCoveredByHeader(tabsRef)}
    >
      <CourseHeaderOptions
        canReadAsAdmin={canReadAsAdmin}
        settingsPath={settingsPath}
        showStudentView={showStudentView}
        studentViewPath={`${studentViewPath + window.location.hash}`}
        courseContext={name}
        showingMobileNav={showingMobileNav}
        ref={headerOptionsRef}
      />
      {!tabContentOnly && courseTabs}
      {!renderTabs?.length && <EmptyCourse name={name} id={id} canManage={canManage} />}
      {currentTab === TAB_IDS.HOME &&
        (courseOverview.body || courseOverview.body?.length === 0 ? (
          <OverviewPage
            content={courseOverview.body}
            url={`/courses/${id}/pages/${courseOverview.url}/edit`}
            canEdit={courseOverview.canEdit}
          />
        ) : (
          <EmptyHome
            pagesPath={pagesPath}
            hasWikiPages={hasWikiPages}
            courseName={name}
            canManage={canManage}
          />
        ))}
      {currentTab === TAB_IDS.GRADES && (
        <GradesPage
          courseId={id}
          courseName={name}
          hideFinalGrades={hideFinalGrades}
          currentUser={currentUser}
          userIsStudent={userIsStudent}
          userIsCourseAdmin={canReadAsAdmin}
          gradingScheme={gradingScheme}
          pointsBasedGradingScheme={pointsBasedGradingScheme}
          restrictQuantitativeData={restrictQuantitativeData}
          scalingFactor={scalingFactor}
        />
      )}
      <ResourcesPage
        cards={[{id, originalName: name, shortName: name, isHomeroom: false, canManage}]}
        cardsSettled={true}
        visible={currentTab === TAB_IDS.RESOURCES}
        showStaff={false}
        isSingleCourse={true}
        customLinks={customLinks}
      />
      {currentTab === TAB_IDS.MODULES && !modulesExist && !canManage && <EmptyModules />}
      {currentTab === TAB_IDS.GROUPS && (
        <GroupsPage
          courseId={id}
          groupsPath={groupsPath}
          showTeacherPage={canReadAsAdmin}
          canManageGroups={canManageGroups}
        />
      )}
    </View>
  )
}

K5Course.propTypes = {
  id: PropTypes.string.isRequired,
  name: PropTypes.string.isRequired,
  bannerImageUrl: PropTypes.string,
  cardImageUrl: PropTypes.string,
  canManage: PropTypes.bool,
  canManageGroups: PropTypes.bool,
  canReadAsAdmin: PropTypes.bool.isRequired,
  color: PropTypes.string,
  defaultTab: PropTypes.string,
  courseOverview: PropTypes.shape({
    body: PropTypes.string,
    url: PropTypes.string,
    canEdit: PropTypes.bool,
  }).isRequired,
  hideFinalGrades: PropTypes.bool.isRequired,
  currentUser: PropTypes.object.isRequired,
  userIsStudent: PropTypes.bool.isRequired,
  showStudentView: PropTypes.bool.isRequired,
  studentViewPath: PropTypes.string.isRequired,
  tabs: PropTypes.arrayOf(PropTypes.object).isRequired,
  groupsPath: PropTypes.string.isRequired,
  settingsPath: PropTypes.string.isRequired,
  pagesPath: PropTypes.string.isRequired,
  hasWikiPages: PropTypes.bool.isRequired,
  hasSyllabusBody: PropTypes.bool.isRequired,
  selfEnrollment: PropTypes.object,
  tabContentOnly: PropTypes.bool,
  gradingScheme: PropTypes.array,
  pointsBasedGradingScheme: PropTypes.bool,
  restrictQuantitativeData: PropTypes.bool,
  scalingFactor: PropTypes.number,
}

export default K5Course
