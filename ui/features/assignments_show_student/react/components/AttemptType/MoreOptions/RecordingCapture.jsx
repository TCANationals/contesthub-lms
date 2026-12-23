import React, {useEffect, useRef, useState} from 'react'
import {func, shape, string} from 'prop-types'
import {useScope as createI18nScope} from '@canvas/i18n'
import {Button} from '@instructure/ui-buttons'
import {View} from '@instructure/ui-view'

const I18n = createI18nScope('assignments_2_file_upload')

const formats = {
  audio: [
    {mimeType: 'audio/webm', extension: 'webm'},
    {mimeType: 'audio/mp4', extension: 'm4a'},
    {mimeType: 'audio/mp4', extension: 'mp4'},
    {mimeType: 'audio/ogg', extension: 'ogg'},
  ],
  video: [
    {mimeType: 'video/webm', extension: 'webm'},
    {mimeType: 'video/mp4', extension: 'mp4'},
  ],
}

export function recordingFormat(kind, allowedExtensions = []) {
  if (!navigator.mediaDevices?.getUserMedia || !window.MediaRecorder?.isTypeSupported) return null

  return formats[kind].find(
    ({extension, mimeType}) =>
      (!allowedExtensions.length || allowedExtensions.some(ext => ext.toLowerCase() === extension)) &&
      window.MediaRecorder.isTypeSupported(mimeType),
  )
}

export default function RecordingCapture({format, onUpload}) {
  const {mimeType, extension} = format
  const video = mimeType.startsWith('video/')
  const livePreview = useRef(null)
  const stop = useRef(null)
  const [phase, setPhase] = useState('idle')
  const [file, setFile] = useState(null)
  const [url, setUrl] = useState(null)
  const active = phase === 'requesting' || phase === 'recording' || phase === 'stopping'

  useEffect(() => {
    if (!file) return
    const previewUrl = URL.createObjectURL(file)
    setUrl(previewUrl)
    return () => URL.revokeObjectURL(previewUrl)
  }, [file])

  useEffect(() => {
    if (!active) return

    const preview = livePreview.current
    const chunks = []
    let disposed = false
    let stream
    let recorder

    function releaseDevices() {
      if (preview) preview.srcObject = null
      stream?.getTracks().forEach(track => {
        track.onended = null
        track.stop()
      })
      stream = null
    }

    function dispose() {
      if (disposed) return
      disposed = true
      window.removeEventListener('pagehide', fail)
      stop.current = null
      releaseDevices()
      if (recorder) {
        recorder.ondataavailable = null
        recorder.onstop = null
        recorder.onerror = null
        if (recorder.state !== 'inactive') recorder.stop()
      }
    }

    function fail() {
      if (disposed) return
      dispose()
      setPhase('error')
    }

    async function start() {
      try {
        stream = await navigator.mediaDevices.getUserMedia({audio: true, video})
        // A permission prompt can outlive the dialog that requested it.
        if (disposed) {
          releaseDevices()
          return
        }
        stream.getTracks().forEach(track => {
          track.onended = fail
        })
        if (preview) preview.srcObject = stream
        recorder = new window.MediaRecorder(stream, {mimeType})
        recorder.onerror = fail
        recorder.ondataavailable = ({data}) => {
          if (data.size) chunks.push(data)
        }
        recorder.onstop = () => {
          releaseDevices()
          const type = (chunks[0]?.type || recorder.mimeType).split(';')[0].toLowerCase()
          if (!chunks.length || type !== mimeType) {
            fail()
            return
          }
          const name = `${video ? 'video' : 'audio'}-${Date.now()}.${extension}`
          setFile(new File(chunks, name, {type}))
          setPhase('review')
        }
        recorder.start()
        stop.current = () => {
          setPhase('stopping')
          if (recorder.state !== 'inactive') recorder.stop()
          releaseDevices()
        }
        setPhase('recording')
      } catch {
        fail()
      }
    }

    window.addEventListener('pagehide', fail)
    start()
    return dispose
  }, [active, extension, mimeType, video])

  const startRecording = () => {
    setFile(null)
    setUrl(null)
    setPhase('requesting')
  }

  return (
    <View as="div" textAlign="center" padding="medium">
      <div role="status">
        {phase === 'idle' &&
          (video
            ? I18n.t('Record with your camera and microphone. Review before uploading.')
            : I18n.t('Record with your microphone. Review before uploading.'))}
        {phase === 'requesting' && I18n.t('Waiting for device access…')}
        {phase === 'recording' && I18n.t('Recording in progress')}
        {phase === 'stopping' && I18n.t('Finishing recording…')}
        {phase === 'review' && I18n.t('Review your recording before uploading.')}
        {phase === 'error' &&
          I18n.t('Recording failed. Check your devices and browser permissions, then try again.')}
      </div>
      {video && active && (
        <video
          aria-label={I18n.t('Live camera preview')}
          ref={livePreview}
          autoPlay
          muted
          playsInline
          style={{maxWidth: '100%', maxHeight: '50vh'}}
        />
      )}
      {url &&
        (video ? (
          <video
            aria-label={I18n.t('Video recording preview')}
            controls
            playsInline
            src={url}
            style={{maxWidth: '100%', maxHeight: '50vh'}}
          />
        ) : (
          <audio aria-label={I18n.t('Audio recording preview')} controls src={url} />
        ))}
      <div>
        {phase === 'recording' ? (
          <Button margin="small" color="primary" onClick={() => stop.current()}>
            {I18n.t('Stop recording')}
          </Button>
        ) : (
          <Button margin="small" disabled={active} onClick={startRecording}>
            {phase === 'review' ? I18n.t('Record again') : I18n.t('Start recording')}
          </Button>
        )}
        {url && (
          <Button color="primary" onClick={() => onUpload(file)}>
            {I18n.t('Upload recording')}
          </Button>
        )}
      </div>
    </View>
  )
}

RecordingCapture.propTypes = {
  format: shape({mimeType: string.isRequired, extension: string.isRequired}).isRequired,
  onUpload: func.isRequired,
}
