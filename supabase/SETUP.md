# Maison d’Aube — Supabase 建库步骤

目标：把「手机号注册、羽毛积分、论坛图文视频、悄悄话私密回复、点单、留言箱、店长后台」从浏览器本地迁移到真正的多人共享后端。

## 1. 创建项目
1. 打开 https://supabase.com/dashboard ，用 GitHub 账号登录（可复用现有 GitHub 账号）
2. 点 **New project** → 填 Name（如 `maison-daube`）、Database Password（随便设，记住即可）、Region 选 **Singapore** 或 **Tokyo**（离国内近）
3. 等约 1~2 分钟项目初始化完成

## 2. 执行建库脚本
1. 左侧菜单点 **SQL Editor** → **New query**
2. 打开本目录的 `schema.sql`，全选复制粘贴到编辑器
3. 点右下角 **Run**
4. 看到 `Maison d’Aube schema ready` 即成功（无报错）

> 脚本幂等，可重复执行；已建的表/函数会跳过或更新，不会丢数据。

## 3. 取两个配置项
左侧菜单点 **Project Settings**（齿轮）→ **API**，复制：
- **Project URL**：形如 `https://xxxxxxxx.supabase.co`
- **anon / public key**：一长串 `eyJhbGciOi...`

把这两个值发给 assistant，即可完成前端接入、联调并重新发布到 GitHub Pages。

## 4. 安全说明
- 前端只用公开的 anon key；所有表的行级权限（RLS）均不对客户端直接开放，读写全部经服务端 RPC 函数校验会话令牌
- 悄悄话、羽毛、删除权限都在数据库层强制隔离，不是前端隐藏
- 店长初始口令 `aube2027`（存在 `app_config` 的 MD5 哈希），进入店长模式后可改
- 当前验证码为演示模式（点「获取验证码」会显示 6 位码，无短信通道）；后续可接 Twilio 等短信服务商升级为真实短信
