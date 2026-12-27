import { temporaryDirectoryPath, readDir, unlink, extname } from '@/utils/fs'

/**
 * 秋雨音乐 iOS 本地媒体元数据降级实现
 * 上游 react-native-local-media-metadata 仅提供 Android 原生模块，
 * iOS 上调用会抛 LINKING_ERROR；这里提供安全空实现，保证在线播放等主流程正常。
 */
export type MusicMetadata = {
  albumName: string
  singer: string
  name: string
}
export type MusicMetadataFull = {
  type: 'mp3' | 'flac' | 'ogg' | 'wav'
  bitrate: string
  interval: number
  size: number
  ext: 'mp3' | 'flac' | 'ogg' | 'wav'
  albumName: string
  singer: string
  name: string
}

export const readMetadata = async(): Promise<MusicMetadataFull | null> => null
export const writeMetadata = async(): Promise<void> => {}
export const writePic = async(): Promise<void> => {}
export const readPic = async(): Promise<string> => ''
export const readLyric = async(): Promise<string> => ''
export const writeLyric = async(): Promise<void> => {}

let cleared = false
const picCachePath = temporaryDirectoryPath + '/local-media-metadata'

export const scanAudioFiles = async(dirPath: string) => {
  const files = await readDir(dirPath)
  return files.filter(file => {
    const ext = extname(file?.name ?? '').toLowerCase()
    return ['mp3', 'flac', 'ogg', 'wav', 'm4a', 'aac'].includes(ext)
  }).map(file => ({
    ...file,
    mimeType: 'audio/' + extname(file?.name ?? ''),
  }))
}

const clearPicCache = async() => {
  await unlink(picCachePath)
  cleared = true
}

export const readPicCache = async(): Promise<string> => {
  if (!cleared) await clearPicCache()
  return ''
}
