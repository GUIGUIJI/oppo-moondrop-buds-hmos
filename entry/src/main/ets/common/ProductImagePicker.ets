import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';

/** 从相册选择产品图并复制到沙箱，返回 file:// URI；取消返回空 */
export async function pickProductImage(ctx: common.UIAbilityContext): Promise<string> {
  const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
  const option: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
  option.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  option.maxSelectNumber = 1;
  const result: photoAccessHelper.PhotoSelectResult = await picker.select(option);
  if (result.photoUris.length === 0 || result.photoUris[0] === '') {
    return '';
  }
  const dest: string = ctx.filesDir + '/device_img_' + Date.now() + '.jpg';
  let srcFile: fileIo.File | null = null;
  let dstFile: fileIo.File | null = null;
  try {
    srcFile = fileIo.openSync(result.photoUris[0], fileIo.OpenMode.READ_ONLY);
    dstFile = fileIo.openSync(dest,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    fileIo.copyFileSync(srcFile.fd, dstFile.fd);
  } finally {
    if (srcFile !== null) { try { fileIo.closeSync(srcFile); } catch (e) { /* 有意忽略 */ } }
    if (dstFile !== null) { try { fileIo.closeSync(dstFile); } catch (e) { /* 有意忽略 */ } }
  }
  return new fileUri.FileUri(dest).toString();
}
