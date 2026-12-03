import { LearningResource } from '../domain/MindMap';

// 2026-12-02：优先国内平台与面向国内学习者的中文网站。只保存原创简介和链接，未抓取教材全文。
// HTTP 200 不等于正文、登录/付费功能或大陆手机网络均已验收；具体条件显示在资料详情。
export const RESOURCE_CATEGORIES: string[] = ['全部', '课程平台', '算法', '系统', '电子', '数值计算', '人工智能'];

export const OPEN_RESOURCES: LearningResource[] = [
  {
    "id": "mooc-cn",
    "title": "中国大学 MOOC · 工科课程",
    "category": "课程平台",
    "description": "按高校和学科查找高等数学、数据结构、计算机组成与电子电路课程。适合先确定课程，再按章节整理导图。",
    "url": "https://www.icourse163.org/",
    "source": "中国大学 MOOC 平台与入驻高校",
    "language": "中文",
    "kind": "高校课程平台",
    "license": "课程、视频与课件以平台协议及授课方条款为准。公开浏览不代表允许下载、转载或再分发；不标为开源。"
  },
  {
    "id": "xuetang-cn",
    "title": "学堂在线 · 大学公开课程",
    "category": "课程平台",
    "description": "查找计算机、数学和工程类课程及专题。适合按先修知识、核心概念与练习顺序组织学习主题。",
    "url": "https://www.xuetangx.com/",
    "source": "学堂在线",
    "language": "中文",
    "kind": "高校课程平台",
    "license": "以来源页条款及具体课程授权为准。未将平台课程认定为开放教材或开源代码，不自动下载或再分发。"
  },
  {
    "id": "oiwiki-cn",
    "title": "OI Wiki · 算法与数据结构",
    "category": "算法",
    "description": "中文算法知识目录，覆盖数组、栈、队列、图论、动态规划与数论。适合梳理概念、复杂度和算法前置关系。",
    "url": "https://oi-wiki.org/",
    "source": "OI Wiki 中文社区",
    "language": "中文",
    "kind": "开放算法知识文档",
    "license": "页面声明内容在 CC BY-SA 4.0 和 SATA 条款下提供，附加条款亦可能适用。使用时核对原页声明，不简写为 MIT。"
  },
  {
    "id": "labuladong-cn",
    "title": "labuladong · 算法学习路线",
    "category": "算法",
    "description": "从数组、链表和二叉树到动态规划的中文算法教程。适合对照代码、可视化思路与题型建立学习路线。",
    "url": "https://labuladong.online/zh/algo/intro/quick-learning-plan/",
    "source": "labuladong 算法笔记",
    "language": "中文",
    "kind": "算法教程与练习平台",
    "license": "以网站使用条款为准；页面标注版权所有。公开可读内容不等于开源，付费内容与配套服务另遵原站约定。"
  },
  {
    "id": "nju-os-cn",
    "title": "南京大学 · 操作系统设计与实现",
    "category": "系统",
    "description": "蒋炎岩老师的操作系统课程，覆盖并发、虚拟化和持久化，并提供讲义与实验入口。适合掌握 C 语言后建立系统知识结构。",
    "url": "https://jyywiki.cn/OS/2024/",
    "source": "南京大学蒋炎岩 · 个人课程网站",
    "language": "中文",
    "kind": "公开课程与讲义",
    "license": "课程页明确标注 CC BY-NC 4.0，包含署名与非商业限制。该声明不自动覆盖外链教材、视频及独立实验代码。"
  },
  {
    "id": "openeuler-cn",
    "title": "openEuler · Linux 系统文档",
    "category": "系统",
    "description": "国内操作系统社区的中文文档中心，涵盖安装、系统管理、网络与开发。适合按系统组件和实际操作组织笔记。",
    "url": "https://docs.openeuler.org/zh/",
    "source": "openEuler 社区",
    "language": "中文",
    "kind": "操作系统公开文档",
    "license": "文档与网站公开内容遵循社区法律声明及各文档自己的授权；操作系统中不同组件的开源许可分别核对，不统一推定为 Apache 或 GPL。"
  },
  {
    "id": "opengauss-cn",
    "title": "openGauss · 数据库学习文档",
    "category": "系统",
    "description": "国产数据库社区的中文文档，涵盖 SQL、数据库安装、事务、索引与运维。适合将数据库概念与操作场景对应起来。",
    "url": "https://docs.opengauss.org/zh/",
    "source": "openGauss 社区",
    "language": "中文",
    "kind": "数据库公开文档",
    "license": "网站内容以社区法律声明及具体文档授权为准；数据库源代码许可与网站内容许可分别核对，不将公开阅读等同于开源。"
  },
  {
    "id": "lceda-cn",
    "title": "嘉立创 EDA · 电路与 PCB 指南",
    "category": "电子",
    "description": "官方中文指南覆盖原理图、PCB 编辑与仿真。适合按元器件、电路连接、布局布线和验证步骤建立工程导图。",
    "url": "https://prodocs.lceda.cn/cn/",
    "source": "嘉立创 EDA 官方文档",
    "language": "中文",
    "kind": "电子设计工具文档",
    "license": "文档页标注版权所有；以来源页条款为准。公开阅读不代表可复制、镜像或再分发；用户项目和工具本身的条款分别核对。"
  },
  {
    "id": "rtthread-cn",
    "title": "RT-Thread · 嵌入式系统文档",
    "category": "电子",
    "description": "国产实时操作系统的中文文档，覆盖线程调度、同步、设备与组件。适合结合单片机和 C 语言学习嵌入式系统。",
    "url": "https://www.rt-thread.org/document/site/",
    "source": "RT-Thread 官方文档团队",
    "language": "中文",
    "kind": "嵌入式文档与开源系统",
    "license": "文档内容以来源页条款为准；RT-Thread 主仓库软件许可为 Apache-2.0，见独立 Gitee LICENSE。软件许可不自动延伸到所有文档和第三方组件。"
  },
  {
    "id": "paddle-cn",
    "title": "飞桨 · 张量与数值计算指南",
    "category": "数值计算",
    "description": "国产深度学习框架的中文指南，覆盖张量、自动微分、线性代数与训练。适合按数学概念、API 和实验步骤整理知识。",
    "url": "https://www.paddlepaddle.org.cn/documentation/docs/zh/guides/index_cn.html",
    "source": "飞桨 PaddlePaddle 官方文档",
    "language": "中文",
    "kind": "数值计算与框架文档",
    "license": "文档内容以来源页条款为准；Paddle 主仓库软件为 Apache-2.0，见独立 Gitee LICENSE。模型、数据集、示例与外部资料须分别核对授权。"
  },
  {
    "id": "mindspore-cn",
    "title": "昇思 MindSpore · 科学计算与学习教程",
    "category": "数值计算",
    "description": "官方中文教程介绍张量、自动微分、模型训练及调试。可将数值运算、数学原理和可运行实验对应成导图。",
    "url": "https://www.mindspore.cn/tutorials/zh-CN/master/index.html",
    "source": "昇思 MindSpore 官方社区",
    "language": "中文",
    "kind": "数值计算与框架教程",
    "license": "教程内容以来源页条款为准；MindSpore 主仓库软件为 Apache-2.0，见独立 Gitee LICENSE。文档、模型和数据集不自动套用代码许可。"
  },
  {
    "id": "modelscope-cn",
    "title": "魔搭 ModelScope · 模型应用文档",
    "category": "人工智能",
    "description": "国内模型社区的中文使用文档，介绍模型检索、推理、训练与部署入口。适合梳理大模型应用开发的基本流程。",
    "url": "https://www.modelscope.cn/docs",
    "source": "魔搭 ModelScope 社区",
    "language": "中文",
    "kind": "模型社区与使用文档",
    "license": "以社区用户协议和具体模型、数据集的许可证为准。模型可下载或公开展示不代表可商用、再分发或无条件使用。"
  },
  {
    "id": "aliyun-bailian-cn",
    "title": "阿里云百炼 · 大模型应用开发",
    "category": "人工智能",
    "description": "国内云平台官方中文指南，介绍模型调用、提示词与应用开发。适合按请求、模型、响应和应用流程组织知识。",
    "url": "https://help.aliyun.com/zh/model-studio/what-is-model-studio",
    "source": "阿里云帮助中心",
    "language": "中文",
    "kind": "大模型平台官方文档",
    "license": "以阿里云法律声明及产品服务条款为准。文档公开阅读不表示服务免费或内容开源；示例代码与模型的具体条款分别核对。"
  }
];

export const RESOURCE_LICENSE_URLS: Record<string, string> = {
  "mooc-cn": "https://www.icourse163.org/topics/mooc_privacy_service/",
  "xuetang-cn": "https://www.xuetangx.com/",
  "oiwiki-cn": "https://oi-wiki.org/",
  "labuladong-cn": "https://labuladong.online/zh/terms/",
  "nju-os-cn": "https://jyywiki.cn/OS/2024/",
  "openeuler-cn": "https://www.openeuler.openatom.cn/zh/other/legal/",
  "opengauss-cn": "https://opengauss.org/zh/legal/",
  "lceda-cn": "https://prodocs.lceda.cn/cn/",
  "rtthread-cn": "https://www.rt-thread.org/",
  "paddle-cn": "https://www.paddlepaddle.org.cn/documentation/docs/zh/guides/index_cn.html",
  "mindspore-cn": "https://www.mindspore.cn/tutorials/zh-CN/master/index.html",
  "modelscope-cn": "https://www.modelscope.cn/protocol/user_agreement",
  "aliyun-bailian-cn": "https://help.aliyun.com/product/67275.html"
};

export function findOpenResources(query: string, category: string): LearningResource[] {
  const terms: string[] = query.trim().toLowerCase().split(/\s+/).filter((term: string): boolean => term.length > 0);
  return OPEN_RESOURCES.filter((resource: LearningResource): boolean => {
    const matchesCategory: boolean = category === '全部' || resource.category === category;
    const haystack: string = resource.title + ' ' + resource.description + ' ' + resource.source + ' ' +
      resource.category + ' ' + resource.kind + ' ' + resource.language + ' ' + resource.license + ' ' + resource.id + ' ' + resource.url + ' ' + RESOURCE_VERIFICATION[resource.id].access;
    return matchesCategory && terms.every((term: string): boolean => haystack.toLowerCase().includes(term));
  });
}

// 本模块登记；资源ID与共享 LearningResource.id 对应，不修改已保存的用户节点资料。
export interface ResourceVerification {
  resourceId: string;
  resourceType: string;
  verifiedAt: string;
  access: string;
  codeLicenseUrl: string;
}

export const RESOURCE_VERIFICATION: Record<string, ResourceVerification> = {
  "mooc-cn": {
    "resourceId": "mooc-cn",
    "resourceType": "高校课程平台",
    "verifiedAt": "2026-12-02",
    "access": "可浏览课程目录；学习、作业通常需登录，认证与部分课程可能收费，以具体课程页为准。",
    "codeLicenseUrl": ""
  },
  "xuetang-cn": {
    "resourceId": "xuetang-cn",
    "resourceType": "高校课程平台",
    "verifiedAt": "2026-12-02",
    "access": "网站依赖 JavaScript；选课、学习和证书等服务可能需要登录或付费，以课程页说明为准。",
    "codeLicenseUrl": ""
  },
  "oiwiki-cn": {
    "resourceId": "oiwiki-cn",
    "resourceType": "开放算法知识文档",
    "verifiedAt": "2026-12-02",
    "access": "中文内容可公开阅读；本应用只跳转原站。原站中的外链、代码托管或附加服务需另行确认。",
    "codeLicenseUrl": ""
  },
  "labuladong-cn": {
    "resourceId": "labuladong-cn",
    "resourceType": "算法教程与练习平台",
    "verifiedAt": "2026-12-02",
    "access": "部分内容可公开阅读，部分课程、练习或服务需要账号或付费，以原站实时说明为准。",
    "codeLicenseUrl": ""
  },
  "nju-os-cn": {
    "resourceId": "nju-os-cn",
    "resourceType": "公开课程与讲义",
    "verifiedAt": "2026-12-02",
    "access": "讲义与课程目录可公开阅读；此入口为明确标注的 2024 年课程归档，视频和实验外链分别遵循各自条件。",
    "codeLicenseUrl": ""
  },
  "openeuler-cn": {
    "resourceId": "openeuler-cn",
    "resourceType": "操作系统公开文档",
    "verifiedAt": "2026-12-02",
    "access": "中文文档可公开访问；下载、社区账号和外链服务以原站说明为准。这里只链接文档，不采集原站全文。",
    "codeLicenseUrl": ""
  },
  "opengauss-cn": {
    "resourceId": "opengauss-cn",
    "resourceType": "数据库公开文档",
    "verifiedAt": "2026-12-02",
    "access": "文档中心可公开访问；不同版本文档与云服务分别按原站条件使用。",
    "codeLicenseUrl": ""
  },
  "lceda-cn": {
    "resourceId": "lceda-cn",
    "resourceType": "电子设计工具文档",
    "verifiedAt": "2026-12-02",
    "access": "文档可公开阅读；编辑器、云项目或增值功能可能需要登录并另有服务条件。",
    "codeLicenseUrl": ""
  },
  "rtthread-cn": {
    "resourceId": "rtthread-cn",
    "resourceType": "嵌入式文档与开源系统",
    "verifiedAt": "2026-12-02",
    "access": "文档站依赖 JavaScript 加载目录和正文；公开文档与商业产品服务分别按原站条件使用。",
    "codeLicenseUrl": "https://gitee.com/rtthread/rt-thread/blob/master/LICENSE"
  },
  "paddle-cn": {
    "resourceId": "paddle-cn",
    "resourceType": "数值计算与框架文档",
    "verifiedAt": "2026-12-02",
    "access": "中文指南可公开阅读；在线算力、数据集、课程或模型服务可能需账号或另行计费。",
    "codeLicenseUrl": "https://gitee.com/paddlepaddle/Paddle/blob/develop/LICENSE"
  },
  "mindspore-cn": {
    "resourceId": "mindspore-cn",
    "resourceType": "数值计算与框架教程",
    "verifiedAt": "2026-12-02",
    "access": "中文教程可公开阅读；master 是持续更新文档，具体运行环境请对照所用框架版本。",
    "codeLicenseUrl": "https://gitee.com/mindspore/mindspore/blob/master/LICENSE"
  },
  "modelscope-cn": {
    "resourceId": "modelscope-cn",
    "resourceType": "模型社区与使用文档",
    "verifiedAt": "2026-12-02",
    "access": "站点依赖 JavaScript；下载模型、在线服务和部分功能需登录，算力与 API 条件以具体服务页为准。",
    "codeLicenseUrl": ""
  },
  "aliyun-bailian-cn": {
    "resourceId": "aliyun-bailian-cn",
    "resourceType": "大模型平台官方文档",
    "verifiedAt": "2026-12-02",
    "access": "帮助文档可公开阅读；调用模型通常需云账号、有效凭据及按产品规则计费，不在本应用中代为开通服务。",
    "codeLicenseUrl": ""
  }
};

export function resourceTopic(resource: LearningResource): string {
  return '请围绕“' + resource.title + '”的学习主题，生成一份工科知识思维导图，包含前置知识、' +
    '核心概念、概念关系、练习建议和学习顺序。参考主题介绍：' + resource.description +
    '\n这里只提供主题与简短介绍，没有读取原站全文；不要声称已阅读、总结或引用原站具体章节。' +
    '请按通用知识组织，并提示用户对照官方资料核实。';
}
