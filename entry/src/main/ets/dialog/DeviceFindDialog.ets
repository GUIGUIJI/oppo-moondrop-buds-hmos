import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { ble, connection } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { EncoLog } from '../spp/EncoSppClient';
import { OppoSession } from '../spp/OppoSession';
import { GaiaClient, GaiaLog } from '../ble/GaiaClient';
import { appendAppLog } from '../common/AppLog';
import { glassInsetBg, themeCardBg, cardGlassBlur, cardGlassBorder, cardGlassGradient, disabledOpacity } from '../common/ImmersiveGlass';
import {
  DeviceBrand, EarbudDevice, DEMO_DEVICES, canonicalModelName, deviceBrand, modelNameByProductId
} from '../common/DeviceCatalog';

interface FindItem {
  id: string;
  name: string;
  brand: DeviceBrand | '';
  source: string;
  paired: boolean;
}

/**
 * 主页「查找设备」弹窗
 * 同时扫描经典蓝牙（OPPO/一加/realme/DIZO）与 BLE（水月雨 GAIA）
 * 默认只显示 OPPO 和水月雨；选中后先验证连接，成功由主页新增卡片并进入控制页
 */
@CustomDialog
export struct DeviceFindDialog {
  controller?: CustomDialogController;
  onConnected: (dev: EarbudDevice, demo: boolean) => void = () => {};
  @StorageLink('dark_theme') isDarkTheme: boolean = true;
  @State devices: FindItem[] = [];
  @State demoMode: boolean = false;
  @State scanning: boolean = false;
  @State onlySupported: boolean = true;
  @State statusText: string = '点击「开始扫描」查找附近的 OPPO / 水月雨耳机';
  @State connectingId: string = '';
  private found: Map<string, FindItem> = new Map<string, FindItem>();
  private scanTimer: number = -1;
  private firstHitTimer: number = -1;
  private publishTimer: number = -1;
  private classicCb: ((ids: string[]) => void) | null = null;
  private bleCb: ((results: Array<ble.ScanResult>) => void) | null = null;

  aboutToDisappear(): void {
    this.stopScan();
  }

  private stopScan(): void {
    if (this.scanTimer !== -1) {
      clearTimeout(this.scanTimer);
      this.scanTimer = -1;
    }
    if (this.firstHitTimer !== -1) {
      clearTimeout(this.firstHitTimer);
      this.firstHitTimer = -1;
    }
    if (this.publishTimer !== -1) {
      clearTimeout(this.publishTimer);
      this.publishTimer = -1;
    }
    try {
      connection.stopBluetoothDiscovery();
    } catch (e) { /* 有意忽略 */ }
    try {
      ble.stopBLEScan();
    } catch (e) { /* 有意忽略 */ }
    if (this.classicCb !== null) {
      try { connection.off('bluetoothDeviceFind', this.classicCb); } catch (e) { /* 有意忽略 */ }
      this.classicCb = null;
    }
    if (this.bleCb !== null) {
      try { ble.off('BLEDeviceFind', this.bleCb); } catch (e) { /* 有意忽略 */ }
      this.bleCb = null;
    }
    this.scanning = false;
    this.publishNow();
  }

  private addItem(id: string, name: string, source: string, paired: boolean): void {
    if (id === '' || name === '') {
      return;
    }
    const brand: DeviceBrand | '' = deviceBrand(name);
    const prev: FindItem | undefined = this.found.get(id);
    const item: FindItem = {
      id: id,
      name: name,
      brand: brand,
      source: source,
      paired: paired || (prev !== undefined && prev.paired)
    };
    // 已配对条目优先保留名称与来源，避免被发现/广播结果覆盖
    if (prev !== undefined && prev.paired && !paired) {
      this.found.set(id, prev);
      this.publish();
      return;
    }
    this.found.set(id, item);
    this.reconcile();
  }

  /** 跨传输去重：OPPO 取经典蓝牙地址，水月雨取真实 BLE 地址 */
  private reconcile(): void {
    const items: FindItem[] = Array.from(this.found.values());
    const classicNames: Set<string> = new Set<string>();
    const bleNames: Set<string> = new Set<string>();
    for (const it of items) {
      const key: string = canonicalModelName(it.name).toLowerCase();
      if (it.source === 'BLE') { bleNames.add(key); }
      else { classicNames.add(key); }
    }
    for (const it of items) {
      const key: string = canonicalModelName(it.name).toLowerCase();
      if (it.brand === 'oppo' && it.source === 'BLE' && classicNames.has(key)) {
        this.found.delete(it.id);
      } else if (it.brand === 'moondrop' && it.source !== 'BLE' && bleNames.has(key)) {
        this.found.delete(it.id);
      }
    }
    this.publish();
  }

  /** 扫描中 80ms 合批刷新，避免 BLE 高频广播导致列表反复重建 */
  private publish(): void {
    if (this.scanning) {
      if (this.publishTimer === -1) {
        this.publishTimer = setTimeout(() => {
          this.publishTimer = -1;
          this.publishNow();
        }, 80);
      }
      return;
    }
    this.publishNow();
  }

  private publishNow(): void {
    const all: FindItem[] = Array.from(this.found.values());
    const supported: FindItem[] = all.filter((d: FindItem) => d.brand !== '');
    const others: FindItem[] = all.filter((d: FindItem) => d.brand === '');
    supported.sort((a: FindItem, b: FindItem) => {
      if (a.paired !== b.paired) { return a.paired ? -1 : 1; }
      return a.name.localeCompare(b.name);
    });
    this.devices = this.onlySupported ? supported : [...supported, ...others];
    // 命中设备后 1.2 秒收尾，不必等满 5 秒
    if (this.scanning && supported.length > 0 && this.firstHitTimer === -1) {
      this.statusText = '已找到 ' + supported.length + ' 台设备，即将停止扫描...';
      this.firstHitTimer = setTimeout(() => {
        this.firstHitTimer = -1;
        if (this.scanning) { this.finishScan(); }
      }, 1200);
    }
  }

  /** 结束扫描并更新状态 */
  private finishScan(): void {
    this.stopScan();
    const count: number = this.devices.length;
    this.statusText = count > 0 ? ('找到 ' + count + ' 台设备，点击连接后加入主页')
      : '未发现设备，请确认耳机已开启并处于配对/连接状态';
  }

  private async ensurePermission(): Promise<boolean> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const at = abilityAccessCtrl.createAtManager();
      const perms: Array<Permissions> = ['ohos.permission.ACCESS_BLUETOOTH'];
      const res = await at.requestPermissionsFromUser(ctx, perms);
      for (let i: number = 0; i < res.authResults.length; i++) {
        if (res.authResults[i] !== 0) { return false; }
      }
      return true;
    } catch (err) {
      appendAppLog('查找设备权限异常: ' + (err as BusinessError).message);
      return false;
    }
  }

  /** 读取已配对设备（含系统虚拟 MAC，OPPO 耳机可直接 SPP 连接） */
  private loadPaired(): void {
    try {
      const ids: string[] = connection.getPairedDevices();
      appendAppLog('查找设备: 已配对 ' + ids.length + ' 台');
      for (const id of ids) {
        let name: string = '';
        try { name = connection.getRemoteDeviceName(id); } catch (e) { continue; }
        if (name !== '') {
          this.addItem(id, name, '已配对', true);
        }
      }
    } catch (err) {
      appendAppLog('读取配对列表失败: ' + (err as BusinessError).message);
    }
  }

  private parseAdvName(buf: ArrayBuffer): string {
    const u8: Uint8Array = new Uint8Array(buf);
    let i: number = 0;
    while (i + 1 < u8.length) {
      const len: number = u8[i];
      if (len === 0 || i + len >= u8.length) { break; }
      const type: number = u8[i + 1];
      if (type === 0x09 || type === 0x08) {
        let s: string = '';
        for (let j: number = i + 2; j < i + 1 + len; j++) {
          s += String.fromCharCode(u8[j]);
        }
        return s;
      }
      i += len + 1;
    }
    return '';
  }

  /** 开始经典蓝牙发现 + BLE 扫描 */
  private async startScan(): Promise<void> {
    if (!(await this.ensurePermission())) {
      this.statusText = '需要蓝牙权限才能查找设备';
      return;
    }
    this.stopScan();
    this.demoMode = false;
    this.found.clear();
    this.devices = [];
    this.scanning = true;
    this.statusText = '正在扫描 OPPO / 水月雨耳机（6 秒）...';
    this.loadPaired();

    // 经典蓝牙发现：补上未配对但可发现的 OPPO 耳机
    try {
      this.classicCb = (ids: string[]): void => {
        for (const id of ids) {
          let name: string = '';
          try { name = connection.getRemoteDeviceName(id); } catch (e) { continue; }
          if (name !== '') {
            this.addItem(id, name, '蓝牙', false);
          }
        }
      };
      connection.on('bluetoothDeviceFind', this.classicCb);
      connection.startBluetoothDiscovery();
    } catch (err) {
      appendAppLog('经典蓝牙扫描失败: ' + (err as BusinessError).message);
    }

    // BLE 扫描：水月雨 GAIA 需要真实 BLE 地址
    try {
      this.bleCb = (results: Array<ble.ScanResult>): void => {
        for (const r of results) {
          let name: string = r.deviceName ?? '';
          if (name === '') {
            try { name = this.parseAdvName(r.data); } catch (e) { name = ''; }
          }
          if (name !== '') {
            this.addItem(r.deviceId, name, 'BLE', false);
          }
        }
      };
      ble.on('BLEDeviceFind', this.bleCb);
      const filters: Array<ble.ScanFilter> = [{}];
      const options: ble.ScanOptions = {
        interval: 0,
        dutyMode: ble.ScanDuty.SCAN_MODE_LOW_LATENCY,
        matchMode: ble.MatchMode.MATCH_MODE_AGGRESSIVE,
        phyType: ble.PhyType.PHY_LE_ALL_SUPPORTED
      };
      ble.startBLEScan(filters, options);
    } catch (err) {
      appendAppLog('BLE 扫描失败: ' + (err as BusinessError).message);
    }

    this.scanTimer = setTimeout(() => {
      this.finishScan();
    }, 5000);
  }

  /** 演示模式：注入模拟耳机，完整走「扫描结果 → 连接 → 主页新增 → 详情页」流程 */
  private startDemo(): void {
    this.stopScan();
    this.demoMode = true;
    this.connectingId = '';
    this.found.clear();
    const list: FindItem[] = [];
    for (const d of DEMO_DEVICES) {
      const item: FindItem = {
        id: d.id, name: d.name, brand: d.brand, source: '演示', paired: true
      };
      this.found.set(d.id, item);
      list.push(item);
    }
    this.devices = list;
    this.statusText = '演示模式：点任一模拟耳机，体验连接后主页新增卡片与详情页';
    appendAppLog('=== 演示模式：注入 ' + list.length + ' 台模拟耳机 ===');
  }

  /** 选中设备：演示模式直接模拟；真实设备先验证链路可连，再回调主页新增卡片 */
  private async selectDevice(item: FindItem): Promise<void> {
    if (item.brand === '' || this.connectingId !== '') {
      return;
    }
    if (this.demoMode || item.source === '演示') {
      this.connectingId = item.id;
      await new Promise<void>((resolve: () => void) => setTimeout(resolve, 350));
      const dev: EarbudDevice = {
        id: item.id, name: canonicalModelName(item.name), brand: item.brand
      };
      appendAppLog('演示连接成功: ' + dev.name + ' | ' + dev.id);
      this.onConnected(dev, true);
      if (this.controller !== undefined) {
        this.controller.close();
      }
      this.connectingId = '';
      return;
    }
    // 连接前必须停止经典蓝牙发现与 BLE 扫描，否则扫描会抢占 GATT/SPP 链路导致 Operation failed / 2900099
    this.stopScan();
    this.connectingId = item.id;
    this.statusText = '正在连接 ' + item.name + ' ...';
    appendAppLog('=== 查找设备连接: ' + item.name + ' | ' + item.id + ' ===');
    const logger: EncoLog = { onLine: (line: string): void => { appendAppLog(line); } };
    try {
      let productId: string = '';
      let color: number = -1;
      if (item.brand === 'oppo') {
        const session: OppoSession = new OppoSession();
        try {
          await session.connectAny(item.id, logger, 0);
          try {
            const p: number[] = await session.request(0x0103, [], 1200);
            if (p.length >= 4) {
              const id: number = (p[1] | (p[2] << 8) | (p[3] << 16)) >>> 0;
              productId = id.toString(16).toUpperCase().padStart(6, '0');
              appendAppLog('productId=' + productId);
            }
          } catch (e) { /* 有意忽略 */ }
          // 配色号，用于自动匹配官方产品图；失败时由 OppoArtwork 按 0..7 探测
          try {
            const c: number[] = await session.request(0x010B, [], 1000);
            if (c.length >= 2) {
              color = c[1];
              appendAppLog('color=' + color);
            }
          } catch (e) { /* 有意忽略 */ }
        } finally {
          session.close();
        }
      } else {
        const gaiaLogger: GaiaLog = { onLine: (line: string): void => { appendAppLog(line); } };
        // 复用全局唯一 GAIA 客户端；验证成功后保留链路，避免详情页再握一次手把耳机挤掉
        const client: GaiaClient = GaiaClient.shared();
        client.setLog(gaiaLogger);
        client.stopScan();
        await client.connect(item.id);
        if (!client.isConnected()) {
          client.disconnect();
          throw new Error('GAIA 连接未建立');
        }
      }
      const resolved: string = modelNameByProductId(productId);
      const dev: EarbudDevice = {
        id: item.id,
        name: resolved !== '' ? resolved : canonicalModelName(item.name),
        brand: item.brand,
        productId: productId,
        color: color >= 0 ? color : undefined
      };
      this.statusText = '连接成功，已加入主页';
      this.onConnected(dev, false);
      if (this.controller !== undefined) {
        this.controller.close();
      }
    } catch (err) {
      const e: BusinessError = err as BusinessError;
      this.statusText = '连接失败：' + (e.message !== undefined ? e.message : '链路未建立')
        + '，请确认耳机已开机、已配对且未被其他设备占用';
      appendAppLog('查找设备连接失败: ' + this.statusText);
    } finally {
      this.connectingId = '';
    }
  }

  private brandIcon(item: FindItem): Resource {
    return item.brand === 'moondrop' ? $r('app.media.moondrop_product') : $r('app.media.enco_product');
  }

  build() {
    Column() {
      // 标题行：居中弹窗内部留白充足，不再靠近状态栏
      Row() {
        Text('查找设备').fontSize(20).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('关闭').fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .borderRadius(14)
          .backgroundColor(glassInsetBg(this.isDarkTheme))
          .onClick(() => {
            this.stopScan();
            if (this.controller !== undefined) { this.controller.close(); }
          })
      }.width('100%').margin({ bottom: 8 })

      Text(this.statusText).fontSize(12).fontColor($r('app.color.text_secondary'))
        .width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ bottom: 8 })

      Row() {
        Text('仅显示 OPPO / 水月雨').fontSize(13).fontColor($r('app.color.text_primary')).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.onlySupported })
          .onChange((v: boolean) => {
            this.onlySupported = v;
            this.publish();
          })
      }.width('100%').padding({ top: 4, bottom: 10 })

      // 列表区：按内容自适应高度并限高（去掉 layoutWeight 撑满全屏），圆角内嵌玻璃容器
      Scroll() {
        Column() {
          if (this.devices.length === 0) {
            Text(this.scanning ? '正在扫描附近耳机...' : '暂无设备，点击下方「开始扫描」')
              .fontSize(12).fontColor($r('app.color.text_secondary'))
              .width('100%').height(84).textAlign(TextAlign.Center)
          } else {
            ForEach(this.devices, (item: FindItem, index: number) => {
              Column() {
                if (index > 0) {
                  Column().width('100%').height(0.5).backgroundColor($r('app.color.divider'))
                }
                Row({ space: 10 }) {
                  Image(this.brandIcon(item)).width(38).height(32).objectFit(ImageFit.Contain)
                  Column({ space: 3 }) {
                    Text(item.name).fontSize(14).fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text_primary'))
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text((item.brand === 'oppo' ? 'OPPO 系列' : (item.brand === 'moondrop' ? '水月雨' : '暂不支持'))
                      + ' · ' + item.source)
                      .fontSize(12).fontColor($r('app.color.text_secondary'))
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  if (item.brand !== '') {
                    Text(this.connectingId === item.id ? '连接中…' : '连接 ›')
                      .fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
                      .padding({ left: 8, right: 2, top: 4, bottom: 4 })
                  }
                }
                .width('100%').padding({ top: 10, bottom: 10 })
                .enabled(item.brand !== '' && this.connectingId === '')
                .opacity(disabledOpacity(item.brand !== ''))
                .onClick(() => { this.selectDevice(item); })
              }.width('100%')
            }, (item: FindItem) => item.id)
          }
        }.width('100%')
      }
      .width('100%')
      .constraintSize({ minHeight: 84, maxHeight: 272 })
      .scrollBar(BarState.Off)
      .padding({ left: 12, right: 12 })
      .borderRadius(18)
      .backgroundColor(glassInsetBg(this.isDarkTheme))
      .margin({ bottom: 16 })

      Row({ space: 10 }) {
        Button(this.scanning ? '扫描中...' : '开始扫描')
          .layoutWeight(1).height(42).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
          .borderRadius(21)
          .backgroundColor($r('app.color.accent'))
          .enabled(!this.scanning)
          .onClick(() => { this.startScan(); })
        Button('模拟演示')
          .layoutWeight(1).height(42).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .borderRadius(21)
          .backgroundColor(glassInsetBg(this.isDarkTheme))
          .onClick(() => { this.startDemo(); })
      }.width('100%')
    }
    .width('100%')
    .constraintSize({ maxHeight: 560 })
    .padding({ left: 18, right: 18, top: 20, bottom: 20 })
    .borderRadius(26)
    .clip(true)
    .backgroundColor(themeCardBg(this.isDarkTheme, 3))
    .backdropBlur(cardGlassBlur(3, false))
    .linearGradient({ angle: 135, colors: cardGlassGradient(3, false) })
    .border({ width: 1, color: cardGlassBorder(3, false) })
    .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
  }
}
