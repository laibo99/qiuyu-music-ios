import RNFS from 'react-native-fs'
import pako from 'pako'

/**
 * 秋雨音乐 iOS 文件系统适配
 *
 * 上游 src/utils/fs.ts 依赖 react-native-file-system（仅 Android 有原生实现），
 * iOS 上会报 "package 'react-native-file-system' doesn't seem to be linked"。
 * 本文件利用 Metro 的 .ios.ts 平台后缀优先解析，改用已链接的 react-native-fs
 * 提供等价 API，避免 iOS 加载 Android 专用原生模块。
 */

export type FileType = {
  name: string
  path: string
  isFile: boolean
  isDirectory: boolean
  lastModified: number
  size: number
  mimeType?: string
}

export const extname = (name: string) => name.lastIndexOf('.') > 0 ? name.substring(name.lastIndexOf('.') + 1) : ''

export const temporaryDirectoryPath = RNFS.CachesDirectoryPath
export const externalStorageDirectoryPath = RNFS.DocumentDirectoryPath
export const privateStorageDirectoryPath = RNFS.DocumentDirectoryPath

export const getExternalStoragePaths = async(): Promise<string[]> => [RNFS.DocumentDirectoryPath]
export const selectManagedFolder = async(): Promise<string | null> => null
export const selectFile = async(): Promise<string | null> => null
export const removeManagedFolder = async(): Promise<void> => {}
export const getManagedFolders = async(): Promise<string[]> => []
export const getPersistedUriList = async(): Promise<string[]> => []

export const readDir = async(path: string): Promise<FileType[]> => {
  const items = await RNFS.readDir(path)
  return items.map(item => ({
    name: item.name,
    path: item.path,
    isFile: item.isFile(),
    isDirectory: item.isDirectory(),
    lastModified: item.mtime ? new Date(item.mtime).getTime() : 0,
    size: item.size ?? 0,
  }))
}

export const unlink = async(path: string) => RNFS.unlink(path)
export const mkdir = async(path: string) => RNFS.mkdir(path)
export const stat = async(path: string) => {
  const s = await RNFS.stat(path)
  const name = path.split('/').pop() ?? path
  return {
    name,
    path,
    isFile: s.isFile(),
    isDirectory: s.isDirectory(),
    canRead: true,
    size: s.size ?? 0,
    lastModified: s.mtime ? new Date(s.mtime).getTime() : 0,
  }
}
export const hash = async(path: string, algorithm: string = 'md5') => RNFS.hash(path, algorithm)
export const readFile = async(path: string, encoding: RNFS.Encoding = 'utf8') => RNFS.readFile(path, encoding)
export const moveFile = async(fromPath: string, toPath: string) => RNFS.moveFile(fromPath, toPath)
export const existsFile = async(path: string) => RNFS.exists(path)
export const rename = async(fromPath: string, toPath: string) => RNFS.moveFile(fromPath, toPath)
export const writeFile = async(path: string, data: string, encoding: RNFS.Encoding = 'utf8') => RNFS.writeFile(path, data, encoding)
export const appendFile = async(path: string, data: string, encoding: RNFS.Encoding = 'utf8') => RNFS.appendFile(path, data, encoding)

export const gzipString = async(data: string): Promise<string> => {
  const zipped = pako.gzip(data)
  let bin = ''
  for (let i = 0; i < zipped.length; i++) bin += String.fromCharCode(zipped[i])
  return globalThis.btoa(bin)
}
export const unGzipString = async(data: string): Promise<string> => {
  const bin = globalThis.atob(data)
  const bytes = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
  return pako.ungzip(bytes, { to: 'string' })
}
export const gzipFile = async(fromPath: string, toPath: string) => {
  const content = await RNFS.readFile(fromPath, 'utf8')
  await RNFS.writeFile(toPath, await gzipString(content), 'utf8')
}
export const unGzipFile = async(fromPath: string, toPath: string) => {
  const content = await RNFS.readFile(fromPath, 'utf8')
  await RNFS.writeFile(toPath, await unGzipString(content), 'utf8')
}

export const downloadFile = (url: string, path: string, options: Omit<RNFS.DownloadFileOptions, 'fromUrl' | 'toFile'> = {}) => {
  if (!options.headers) {
    options.headers = {
      'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
    }
  }
  return RNFS.downloadFile({ fromUrl: url, toFile: path, ...options })
}
export const stopDownload = (jobId: number) => RNFS.stopDownload(jobId)
