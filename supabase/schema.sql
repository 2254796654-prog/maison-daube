-- ============================================================================
-- Maison d'Aube — Supabase 后端初始化脚本
-- 用法：Supabase 控制台 → SQL Editor → New query → 全选粘贴 → Run
-- 设计：所有数据表启用 RLS 且不对 anon 直接开放；全部读写经 SECURITY DEFINER
--       RPC 函数，在服务端校验会员会话令牌 / 店长令牌，实现真正的权限隔离。
-- 前端只使用公开的 anon key，不含任何 service_role 密钥。
-- ============================================================================

-- 0. 扩展（生成 UUID）
create extension if not exists pgcrypto;

-- 1. 全局配置（店长口令哈希、留言箱开关、主题、舰长回馈等）
create table if not exists app_config (
  key   text primary key,
  value jsonb not null
);
-- 初始店长口令 070844（MD5）；在店长设置里可改
insert into app_config(key,value) values
  ('manager_pass_hash', to_jsonb(md5('070844'))),
  ('settings', '{"mailbox":{"open":false,"title":"","desc":""},"captain":{"month":"","title":"","note":""},"manualLive":null,"proxyUrl":""}'::jsonb)
on conflict (key) do nothing;

-- 2. 会员表（no 自增即会员编号，按注册顺序 No.0001 起）
create table if not exists members (
  id             uuid primary key default gen_random_uuid(),
  no             bigint generated always as identity unique,
  phone          text unique not null,
  nick           text not null default '匿名常客',
  feathers       int not null default 0,
  last_checkin   text not null default '',
  daily_earn     int not null default 0,
  daily_date     text not null default '',
  liked_posts    jsonb not null default '{}'::jsonb,
  ledger         jsonb not null default '[]'::jsonb,
  session_token  text unique,
  created_at     timestamptz not null default now()
);

-- 3. 演示验证码（纯静态站无短信通道，正式接入短信服务商后可替换）
create table if not exists sms_codes (
  phone      text primary key,
  code       text not null,
  expires_at timestamptz not null
);

-- 4. 店长会话
create table if not exists manager_sessions (
  token      text primary key,
  created_at timestamptz not null default now()
);

-- 5. 论坛帖子 / 评论（媒体以 JSON 数组存 URL，图片视频走 Storage）
create table if not exists threads (
  id         text primary key,
  cat        text not null default 'chat',
  nick       text not null,
  member_id  uuid,
  is_manager boolean not null default false,
  title      text not null default '',
  body       text not null default '',
  imgs       jsonb not null default '[]'::jsonb,
  videos     jsonb not null default '[]'::jsonb,
  likes      int not null default 0,
  liked_by   jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);
create table if not exists replies (
  id         text primary key,
  thread_id  text not null references threads(id) on delete cascade,
  nick       text not null,
  member_id  uuid,
  is_manager boolean not null default false,
  body       text not null default '',
  imgs       jsonb not null default '[]'::jsonb,
  videos     jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

-- 6. 悄悄话（私密：仅对应会员与店长可见）
create table if not exists whispers (
  id          text primary key,
  member_id   uuid not null,
  nick        text not null,
  body        text not null,
  reply_body  text,
  reply_at    timestamptz,
  created_at  timestamptz not null default now()
);

-- 7. 视频鉴赏投稿
create table if not exists videos (
  id         text primary key,
  member_id  uuid,
  nick       text not null,
  title      text not null default '',
  url        text not null,
  note       text not null default '',
  created_at timestamptz not null default now()
);

-- 8. 留言箱留言 / 饮品点单 / 羽毛流水
create table if not exists mailbox_messages (
  id         text primary key,
  member_id  uuid,
  nick       text not null,
  body       text not null,
  created_at timestamptz not null default now()
);
create table if not exists orders (
  id         text primary key,
  member_id  uuid not null,
  nick       text not null,
  drink      text not null,
  spent      int not null default 150,
  fulfilled  boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists feather_ledger (
  id         bigserial primary key,
  member_id  uuid not null,
  delta      int not null,
  reason     text not null,
  created_at timestamptz not null default now()
);

-- 9. 店长可编辑内容：节目单 / 日志 / 录播日历 / 舰长回馈
create table if not exists programs (
  id    text primary key,
  day   text, "en" text, time text, title text, sub text, tag text, sort int default 0
);
create table if not exists journal (
  id    text primary key,
  no    text, date text, title text, body text, mood text, sort int default 0
);
create table if not exists recordings (
  id         text primary key,
  date       text not null,
  title      text not null default '',
  url        text not null default '',
  created_at timestamptz not null default now()
);
create table if not exists captain_items (
  id    text primary key,
  title text not null default '',
  body  text not null default '',
  sort  int default 0
);

-- 11. 礼物收货地址（粉丝自填，店长看全部）
create table if not exists gift_addresses (
  id         text primary key,
  member_id  uuid,
  nick       text not null default '',
  no         text not null default '',
  gift_type  text not null,           -- 舰长礼物 / 抽奖礼物 / 提督礼物 / 总督礼物
  receiver   text not null,           -- 收货人
  phone      text not null,           -- 联系电话
  address    text not null,           -- 收货地址
  note       text not null default '',-- 备注
  created_at timestamptz not null default now()
);

-- 12. 观测角（店长录入：粉丝牌排名 / 每月大航海）
create table if not exists obs_records (
  id         text primary key,
  kind       text not null,           -- badge（粉丝牌排名） / voyage（每月大航海）
  month      text not null default '',-- YYYY-MM，按归月分组
  rank       int not null default 0,  -- 排名（粉丝牌从高到低）
  nick       text not null,
  no         text not null default '',
  level      text not null default '',-- 粉丝牌等级 / 大航海身份（舰长/提督/总督）
  val        text not null default '',-- 补充数值（粉丝牌等级数字 / 消费或时长）
  note       text not null default '',
  sort       int not null default 0,
  created_at timestamptz not null default now()
);

-- 10. 全员启用 RLS，不对 anon / authenticated 直接开放任何表
alter table app_config        enable row level security;
alter table members           enable row level security;
alter table sms_codes         enable row level security;
alter table manager_sessions  enable row level security;
alter table threads           enable row level security;
alter table replies           enable row level security;
alter table whispers          enable row level security;
alter table videos            enable row level security;
alter table mailbox_messages  enable row level security;
alter table orders            enable row level security;
alter table feather_ledger    enable row level security;
alter table programs          enable row level security;
alter table journal           enable row level security;
alter table recordings        enable row level security;
alter table captain_items     enable row level security;
alter table gift_addresses    enable row level security;
alter table obs_records       enable row level security;

-- ============================================================================
-- 内部辅助函数
-- ============================================================================
create or replace function _today() returns text language sql stable as $$
  select to_char(now() at time zone 'utc','YYYY-MM-DD');
$$;

-- 令牌解析：返回 (is_manager, member_id)。无效令牌抛异常
create or replace function _actor(p_token text)
returns table(is_manager boolean, member_id uuid) language plpgsql security definer set search_path = public as $$
  declare mid uuid;
  begin
    if p_token is null or p_token = '' then
      raise exception '未登录或会话已失效';
    end if;
    if exists(select 1 from manager_sessions where token = p_token) then
      return query select true, null::uuid;
      return;
    end if;
    select id into mid from members where session_token = p_token;
    if mid is null then
      raise exception '会话已失效，请重新登录';
    end if;
    return query select false, mid;
  end;
$$;

create or replace function _me(p_token text) returns members language plpgsql security definer set search_path = public as $$
  declare m members;
  begin
    select * into m from members where session_token = p_token;
    if m.id is null then raise exception '会话已失效，请重新登录'; end if;
    return m;
  end;
$$;

create or replace function _require_manager(p_token text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from manager_sessions where token = p_token) then
    raise exception '需要店长权限';
  end if;
end;
$$;

-- 组装对前端友好的完整快照
create or replace function _snapshot(p_token text)
returns jsonb language plpgsql security definer set search_path = public as $$
  declare
    a record;
    me members;
    is_mgr boolean := false;
    mid uuid := null;
    cfg jsonb;
    res jsonb;
  begin
    if p_token is not null and p_token <> '' then
      select * into a from _actor(p_token);
      is_mgr := a.is_manager;
      mid := a.member_id;
    end if;
    if not is_mgr and mid is not null then
      select * into me from members where id = mid;
    end if;
    select value into cfg from app_config where key = 'settings';

    res := jsonb_build_object(
      'ok', true,
      'manager', is_mgr,
      'my_uid', case when is_mgr then 'owner' when me.id is not null then 'm' || me.id::text else 'guest' end,
      'my_no', case when me.id is not null then 'No.' || lpad(me.no::text,4,'0') else null end,
      'my_nick', case when is_mgr then '店长' when me.id is not null then me.nick else '' end,
      'my_phone', case when me.id is not null then me.phone else null end,
      'feathers', coalesce(me.feathers,0),
      'lastCheckin', coalesce(me.last_checkin,''),
      'dailyEarn', coalesce(me.daily_earn,0),
      'dailyDate', coalesce(me.daily_date,_today()),
      'likedPosts', coalesce(me.liked_posts,'{}'::jsonb),
      'ledger', coalesce(me.ledger,'[]'::jsonb),
      'settings', cfg,
      'program', coalesce((select jsonb_agg(jsonb_build_object('id',id,'day',day,'en',"en",'time',time,'title',title,'sub',sub,'tag',tag) order by sort, id) from programs),'[]'::jsonb),
      'journal', coalesce((select jsonb_agg(jsonb_build_object('id',id,'no',no,'date',date,'title',title,'body',body,'mood',mood) order by sort desc, id) from journal),'[]'::jsonb),
      'videos', coalesce((select jsonb_agg(jsonb_build_object('id',id,'uid',coalesce(member_id::text,''),'nick',nick,'title',title,'url',url,'note',note,'t',extract(epoch from created_at)*1000) order by created_at desc) from videos),'[]'::jsonb),
      'whispers', coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'uid','m'||w.member_id::text,'no','No.'||lpad(mb.no::text,4,'0'),'nick',w.nick,'body',w.body,'t',extract(epoch from w.created_at)*1000,
          'reply', case when w.reply_body is not null then jsonb_build_object('body',w.reply_body,'t',extract(epoch from w.reply_at)*1000) else null end) order by w.created_at desc)
        from whispers w join members mb on mb.id = w.member_id where is_mgr or w.member_id = mid),'[]'::jsonb),
      'mailbox', jsonb_build_object(
        'open', coalesce((cfg->'mailbox'->>'open')::boolean,false),
        'title', cfg->'mailbox'->>'title',
        'desc', cfg->'mailbox'->>'desc',
        'messages', coalesce((select jsonb_agg(jsonb_build_object('id',mm.id,'uid','m'||mm.member_id::text,'no','No.'||lpad(mb.no::text,4,'0'),'nick',mm.nick,'body',mm.body,'t',extract(epoch from mm.created_at)*1000) order by mm.created_at desc)
          from mailbox_messages mm join members mb on mb.id = mm.member_id where is_mgr or mm.member_id = mid),'[]'::jsonb)
      ),
      'orders', coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'uid','m'||o.member_id::text,'no','No.'||lpad(mb.no::text,4,'0'),'nick',o.nick,'drink',o.drink,'spent',o.spent,'fulfilled',o.fulfilled,'t',extract(epoch from o.created_at)*1000) order by o.created_at desc)
        from orders o join members mb on mb.id = o.member_id where is_mgr or o.member_id = mid),'[]'::jsonb),
      'recordings', coalesce((select jsonb_agg(jsonb_build_object('id',id,'date',date,'title',title,'url',url,'t',extract(epoch from created_at)*1000) order by date desc) from recordings),'[]'::jsonb),
      'captain', jsonb_build_object(
        'month', cfg->'captain'->>'month', 'title', cfg->'captain'->>'title', 'note', cfg->'captain'->>'note',
        'items', coalesce((select jsonb_agg(jsonb_build_object('id',id,'title',title,'body',body) order by sort, id) from captain_items),'[]'::jsonb)
      ),
      'threads', coalesce((select jsonb_agg(
          jsonb_build_object('id',id,'cat',cat,'nick',nick,'uid',case when is_manager then 'owner' else 'm'||coalesce(member_id::text,'') end,
            'badge',is_manager,'title',title,'body',body,'imgs',imgs,'videos',videos,'likes',likes,
            'liked', case when mid is not null then liked_by ? mid::text else false end,
            't',extract(epoch from created_at)*1000,
            'replies', coalesce((select jsonb_agg(jsonb_build_object('id',rn.id,'nick',rn.nick,'uid',case when rn.is_manager then 'owner' else 'm'||coalesce(rn.member_id::text,'') end,
                'badge',rn.is_manager,'body',rn.body,'imgs',rn.imgs,'videos',rn.videos,'t',extract(epoch from rn.created_at)*1000) order by rn.created_at)
              from replies rn where rn.thread_id = t.id),'[]'::jsonb))
        order by created_at desc) from threads t),'[]'::jsonb),
      'stats', jsonb_build_object('today', (select count(*) from members where last_checkin = _today()), 'total', 2346 + (select count(*) from members)),
      'giftAddresses', coalesce((select jsonb_agg(jsonb_build_object(
          'id',ga.id,'uid',case when ga.member_id is not null then 'm'||ga.member_id::text else 'guest' end,
          'no',ga.no,'nick',ga.nick,'giftType',ga.gift_type,'receiver',ga.receiver,'phone',ga.phone,
          'address',ga.address,'note',ga.note,'t',extract(epoch from ga.created_at)*1000) order by ga.created_at desc)
        from gift_addresses ga where is_mgr or ga.member_id = mid),'[]'::jsonb),
      'observatory', jsonb_build_object(
        'badges', coalesce((select jsonb_agg(jsonb_build_object('id',id,'rank',rank,'nick',nick,'no',no,'level',level,'val',val,'note',note,'month',month)
          order by rank asc, sort asc, id) from obs_records where kind='badge'),'[]'::jsonb),
        'voyages', coalesce((select jsonb_agg(jsonb_build_object('id',id,'month',month,'rank',rank,'nick',nick,'no',no,'level',level,'val',val,'note',note)
          order by month desc, sort asc, id) from obs_records where kind='voyage'),'[]'::jsonb),
        'topSpend', coalesce((select jsonb_agg(jsonb_build_object('uid','m'||o.member_id::text,'no','No.'||lpad(mb.no::text,4,'0'),'nick',mb.nick,'spent',o.spent)
          order by o.spent desc, o.member_id) from (
            select member_id, sum(spent)::int as spent from orders
            where to_char(created_at at time zone 'utc','YYYY-MM') = to_char(now() at time zone 'utc','YYYY-MM')
            group by member_id order by spent desc limit 10
          ) o join members mb on mb.id = o.member_id),'[]'::jsonb),
        'month', to_char(now() at time zone 'utc','YYYY-MM')
      )
    );
    if is_mgr then
      res := res || jsonb_build_object('roster', coalesce((
        select jsonb_agg(jsonb_build_object('uid','m'||id::text,'no', 'No.'||lpad(no::text,4,'0'), 'nick', nick,
          'phone', left(phone,3)||'****'||right(phone,4), 'feathers', feathers,
          'joined', to_char(created_at at time zone 'utc','YYYY-MM-DD HH24:MI')) order by no)
        from members),'[]'::jsonb));
    end if;
    return res;
  end;
$$;

-- ============================================================================
-- 会员注册 / 登录（手机号 + 验证码）
-- ============================================================================
create or replace function request_code(p_phone text) returns text
language plpgsql security definer set search_path = public as $$
  declare code text;
  begin
    if p_phone !~ '^1[3-9][0-9]{9}$' then raise exception '请输入正确的 11 位手机号'; end if;
    code := lpad(floor(random()*1000000)::text, 6, '0');
    insert into sms_codes(phone,code,expires_at) values (p_phone, code, now()+interval '10 minutes')
      on conflict (phone) do update set code = excluded.code, expires_at = excluded.expires_at;
    return code; -- 演示模式：正式上线改为调用短信服务商，不在前端展示
  end;
$$;

create or replace function auth_member(p_phone text, p_code text, p_nick text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
  declare
    m members;
    tok text;
    v_nick text;
  begin
    if p_phone !~ '^1[3-9][0-9]{9}$' then raise exception '请输入正确的 11 位手机号'; end if;
    if not exists(select 1 from sms_codes where phone = p_phone and code = p_code and expires_at > now()) then
      raise exception '验证码错误或已过期';
    end if;
    delete from sms_codes where phone = p_phone;
    tok := gen_random_uuid()::text;
    select * into m from members where phone = p_phone;
    if m.id is null then
      v_nick := coalesce(nullif(trim(coalesce(p_nick,'')),''), '常客'||right(p_phone,4));
      insert into members(phone, nick, session_token, daily_date)
        values (p_phone, v_nick, tok, _today()) returning * into m;
    else
      v_nick := coalesce(nullif(trim(coalesce(p_nick,'')),''), m.nick);
      update members set session_token = tok, nick = v_nick where id = m.id returning * into m;
    end if;
    return jsonb_build_object(
      'token', tok, 'no', 'No.'||lpad(m.no::text,4,'0'), 'nick', m.nick,
      'feathers', m.feathers, 'snapshot', _snapshot(tok)
    );
  end;
$$;

create or replace function get_snapshot(p_token text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if p_token is null or p_token = '' then
    -- 访客：仅公开内容，无个人数据
    return _snapshot(null);
  end if;
  return _snapshot(p_token);
end;
$$;

-- ============================================================================
-- 店长登录 / 改口令
-- ============================================================================
-- 会员修改称呼
create or replace function m_set_nick(p_token text, p_nick text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members; nn text;
  begin
    select * into m from _me(p_token);
    nn := nullif(trim(coalesce(p_nick,'')),'');
    if nn is null then raise exception '称呼不能为空'; end if;
    update members set nick = nn where id = m.id;
    return _snapshot(p_token);
  end;
$$;

create or replace function manager_login(p_pass text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare tok text;
  begin
    if not exists(select 1 from app_config where key='manager_pass_hash' and value = to_jsonb(md5(p_pass))) then
      raise exception '店长口令不正确';
    end if;
    tok := 'mgr_' || gen_random_uuid()::text;
    insert into manager_sessions(token) values (tok);
    return jsonb_build_object('token', tok, 'snapshot', _snapshot(tok));
  end;
$$;

create or replace function manager_set_pass(p_manager_token text, p_new_pass text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _require_manager(p_manager_token);
  update app_config set value = to_jsonb(md5(p_new_pass)) where key='manager_pass_hash';
end;
$$;

-- ============================================================================
-- 会员写操作（羽毛 / 签到 / 论坛 / 视频 / 悄悄话 / 留言 / 点单）
-- ============================================================================
create or replace function m_add_feather(p_token text, p_reason text, p_point int default 1, p_bypass boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
  declare m members; cap int := 10; newf int; newd int; newled jsonb;
  begin
    select * into m from _me(p_token);
    if m.daily_date <> _today() then m.daily_date := _today(); m.daily_earn := 0; end if;
    if p_point > 0 and not p_bypass and m.daily_earn >= cap then
      return jsonb_build_object('ok',false,'msg','今日活跃积分已达上限，明天再来吧 🪶');
    end if;
    newf := m.feathers + p_point;
    newd := case when p_point > 0 and not p_bypass then m.daily_earn + p_point else m.daily_earn end;
    newled := jsonb_build_array(jsonb_build_object('t', (extract(epoch from now())*1000)::bigint, 'delta', p_point, 'reason', p_reason)) || m.ledger;
    if jsonb_array_length(newled) > 80 then
      newled := (select jsonb_agg(v order by i) from jsonb_array_elements(newled) with ordinality as t(v,i) where i <= 80);
    end if;
    update members set feathers=newf, daily_earn=newd, daily_date=m.daily_date, ledger=newled where id=m.id;
    return jsonb_build_object('ok',true,'feathers',newf);
  end;
$$;

create or replace function m_checkin(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members;
  begin
    select * into m from _me(p_token);
    if m.last_checkin = _today() then return jsonb_build_object('ok',false,'msg','今天已经签到过啦，明天再来 🪶'); end if;
    update members set last_checkin=_today(), daily_date=_today() where id=m.id;
    perform m_add_feather(p_token, '每日签到', 1, true);
    return jsonb_build_object('ok',true,'feathers',(select feathers from members where id=m.id),'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_create_thread(p_token text, p_cat text, p_title text, p_body text, p_imgs jsonb default '[]', p_videos jsonb default '[]')
returns jsonb language plpgsql security definer set search_path = public as $$
  declare m members; tid text; a record;
  begin
    select * into a from _actor(p_token);
    tid := 't' || (extract(epoch from now())*1000)::text;
    if a.is_manager then
      insert into threads(id,cat,nick,is_manager,title,body,imgs,videos) values (tid,p_cat,'店长',true,p_title,p_body,p_imgs,p_videos);
    else
      select * into m from _me(p_token);
      insert into threads(id,cat,nick,member_id,title,body,imgs,videos) values (tid,p_cat,m.nick,m.id,p_title,p_body,p_imgs,p_videos);
      perform m_add_feather(p_token, '论坛发帖', 1, false);
    end if;
    return jsonb_build_object('ok',true,'id',tid,'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_create_reply(p_token text, p_thread_id text, p_body text, p_imgs jsonb default '[]', p_videos jsonb default '[]')
returns jsonb language plpgsql security definer set search_path = public as $$
  declare m members; a record;
  begin
    select * into a from _actor(p_token);
    if not exists(select 1 from threads where id=p_thread_id) then raise exception '帖子不存在'; end if;
    if a.is_manager then
      insert into replies(id,thread_id,nick,is_manager,body,imgs,videos) values ('r'||gen_random_uuid()::text,p_thread_id,'店长',true,p_body,p_imgs,p_videos);
    else
      select * into m from _me(p_token);
      insert into replies(id,thread_id,nick,member_id,body,imgs,videos) values ('r'||gen_random_uuid()::text,p_thread_id,m.nick,m.id,p_body,p_imgs,p_videos);
      perform m_add_feather(p_token, '论坛回帖', 1, false);
    end if;
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_like_thread(p_token text, p_thread_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members; a record; liked boolean; cur jsonb; newlikes int;
  begin
    select * into a from _actor(p_token);
    if a.is_manager then raise exception '店长账号不参与点赞'; end if;
    select * into m from _me(p_token);
    select liked_by,likes into cur,newlikes from threads where id=p_thread_id;
    if cur ? m.id::text then
      liked := false; newlikes := greatest(0,newlikes-1);
      update threads set liked_by = cur - m.id::text, likes = newlikes where id=p_thread_id;
    else
      liked := true; newlikes := newlikes+1;
      update threads set liked_by = cur || jsonb_build_array(m.id::text), likes = newlikes where id=p_thread_id;
      perform m_add_feather(p_token, '论坛互动「请喝一杯」', 1, false);
    end if;
    return jsonb_build_object('ok',true,'likes',newlikes,'likeAction',liked,'snapshot',_snapshot(p_token));
  end;
$$;

-- 删除整帖：仅发帖本人或店长
create or replace function m_delete_thread(p_token text, p_thread_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare a record; t threads;
  begin
    select * into a from _actor(p_token);
    select * into t from threads where id=p_thread_id;
    if t.id is null then raise exception '帖子不存在'; end if;
    if not (a.is_manager or (a.member_id is not null and t.member_id = a.member_id)) then
      raise exception '只有发帖本人或店长可以删除';
    end if;
    delete from threads where id=p_thread_id;
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

-- 删除评论：仅该评论本人或店长
create or replace function m_delete_reply(p_token text, p_thread_id text, p_reply_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare a record; r replies;
  begin
    select * into a from _actor(p_token);
    select * into r from replies where id=p_reply_id and thread_id=p_thread_id;
    if r.id is null then raise exception '评论不存在'; end if;
    if not (a.is_manager or (a.member_id is not null and r.member_id = a.member_id)) then
      raise exception '只有评论本人或店长可以删除';
    end if;
    delete from replies where id=p_reply_id;
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_submit_video(p_token text, p_title text, p_url text, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members;
  begin
    select * into m from _me(p_token);
    if p_url !~* '^https?://' then raise exception '请填写以 http:// 或 https:// 开头的有效链接'; end if;
    insert into videos(id,member_id,nick,title,url,note) values ('v'||gen_random_uuid()::text,m.id,m.nick,p_title,p_url,p_note);
    perform m_add_feather(p_token, '投稿视频鉴赏', 1, false);
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_send_whisper(p_token text, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members;
  begin
    select * into m from _me(p_token);
    insert into whispers(id,member_id,nick,body) values ('w'||gen_random_uuid()::text,m.id,m.nick,p_body);
    perform m_add_feather(p_token, '悄悄话给店长', 1, false);
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_mailbox_msg(p_token text, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members; cfg jsonb;
  begin
    select * into m from _me(p_token);
    select value into cfg from app_config where key='settings';
    if coalesce((cfg->'mailbox'->>'open')::boolean,false) = false then raise exception '留言箱尚未开启'; end if;
    insert into mailbox_messages(id,member_id,nick,body) values ('mb'||gen_random_uuid()::text,m.id,m.nick,p_body);
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

-- 点单兑换：满 150 根羽毛扣减并生成点单
create or replace function m_redeem(p_token text, p_drink text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members; cost int := 150; newf int; newled jsonb;
  begin
    select * into m from _me(p_token);
    if m.feathers < cost then raise exception '羽毛还不够哦，还差 % 根 🪶', cost - m.feathers; end if;
    newf := m.feathers - cost;
    newled := jsonb_build_array(jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'delta',-cost,'reason','点单 '||p_drink||'（店长现实请客）')) || m.ledger;
    insert into orders(id,member_id,nick,drink,spent) values ('o'||gen_random_uuid()::text,m.id,m.nick,p_drink,cost);
    update members set feathers=newf, ledger=newled where id=m.id;
    return jsonb_build_object('ok',true,'feathers',newf,'snapshot',_snapshot(p_token));
  end;
$$;

-- ============================================================================
-- 店长写操作（设置 / 内容增删改 / 回复悄悄话 / 核销点单）
-- ============================================================================
create or replace function mgr_set_settings(p_token text, p_settings jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _require_manager(p_token);
  update app_config set value = p_settings where key='settings';
  return _snapshot(p_token);
end;
$$;

create or replace function mgr_upsert_program(p_token text, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare v_id text := coalesce(p_item->>'id','pg'||gen_random_uuid()::text);
  begin
    perform _require_manager(p_token);
    insert into programs(id,day,"en",time,title,sub,tag,sort)
      values (v_id,p_item->>'day',p_item->>'en',p_item->>'time',p_item->>'title',p_item->>'sub',p_item->>'tag',coalesce((p_item->>'sort')::int,0))
      on conflict (id) do update set day=excluded.day,"en"=excluded."en",time=excluded.time,title=excluded.title,sub=excluded.sub,tag=excluded.tag,sort=excluded.sort;
    return _snapshot(p_token);
  end;
$$;
create or replace function mgr_delete_program(p_token text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin perform _require_manager(p_token); delete from programs where id=p_id; return _snapshot(p_token); end;
$$;

create or replace function mgr_upsert_journal(p_token text, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare v_id text := coalesce(p_item->>'id','jn'||gen_random_uuid()::text);
  begin
    perform _require_manager(p_token);
    insert into journal(id,no,date,title,body,mood,sort)
      values (v_id,p_item->>'no',p_item->>'date',p_item->>'title',p_item->>'body',p_item->>'mood',coalesce((p_item->>'sort')::int,0))
      on conflict (id) do update set no=excluded.no,date=excluded.date,title=excluded.title,body=excluded.body,mood=excluded.mood,sort=excluded.sort;
    return _snapshot(p_token);
  end;
$$;
create or replace function mgr_delete_journal(p_token text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin perform _require_manager(p_token); delete from journal where id=p_id; return _snapshot(p_token); end;
$$;

create or replace function mgr_upsert_recording(p_token text, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare v_id text := coalesce(p_item->>'id','rec'||gen_random_uuid()::text);
  begin
    perform _require_manager(p_token);
    insert into recordings(id,date,title,url) values (v_id,p_item->>'date',p_item->>'title',p_item->>'url')
      on conflict (id) do update set date=excluded.date,title=excluded.title,url=excluded.url;
    return _snapshot(p_token);
  end;
$$;
create or replace function mgr_delete_recording(p_token text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin perform _require_manager(p_token); delete from recordings where id=p_id; return _snapshot(p_token); end;
$$;

create or replace function mgr_upsert_captain_item(p_token text, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare v_id text := coalesce(p_item->>'id','cp'||gen_random_uuid()::text);
  begin
    perform _require_manager(p_token);
    insert into captain_items(id,title,body,sort) values (v_id,p_item->>'title',p_item->>'body',coalesce((p_item->>'sort')::int,0))
      on conflict (id) do update set title=excluded.title,body=excluded.body,sort=excluded.sort;
    return _snapshot(p_token);
  end;
$$;
create or replace function mgr_delete_captain_item(p_token text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin perform _require_manager(p_token); delete from captain_items where id=p_id; return _snapshot(p_token); end;
$$;

create or replace function mgr_reply_whisper(p_token text, p_whisper_id text, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _require_manager(p_token);
  update whispers set reply_body=p_body, reply_at=now() where id=p_whisper_id;
  return _snapshot(p_token);
end;
$$;

create or replace function mgr_fulfill_order(p_token text, p_order_id text, p_fulfilled boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _require_manager(p_token);
  update orders set fulfilled=p_fulfilled where id=p_order_id;
  return _snapshot(p_token);
end;
$$;

create or replace function mgr_delete_video(p_token text, p_video_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin perform _require_manager(p_token); delete from videos where id=p_video_id; return _snapshot(p_token); end;
$$;
create or replace function mgr_delete_mailbox_msg(p_token text, p_msg_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin perform _require_manager(p_token); delete from mailbox_messages where id=p_msg_id; return _snapshot(p_token); end;
$$;


-- ============================================================================
-- 礼物收货地址（粉丝自填，店长看全部）
-- ============================================================================
create or replace function m_save_gift_address(
  p_token text, p_gift_type text, p_receiver text, p_phone text,
  p_address text, p_note text default '', p_id text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare m members; gid text;
  begin
    select * into m from _me(p_token);
    if p_gift_type not in ('舰长礼物','抽奖礼物','提督礼物','总督礼物') then
      raise exception '请选择有效的礼物类型';
    end if;
    if nullif(trim(p_receiver),'') is null or nullif(trim(p_phone),'') is null or nullif(trim(p_address),'') is null then
      raise exception '收货人、联系电话、收货地址均为必填';
    end if;
    if p_id is not null and p_id <> '' then
      update gift_addresses set gift_type=p_gift_type, receiver=trim(p_receiver), phone=trim(p_phone),
        address=trim(p_address), note=coalesce(p_note,'')
      where id=p_id and member_id=m.id;
      if not found then raise exception '只能修改自己填写的地址'; end if;
      gid := p_id;
    else
      gid := 'ga'||gen_random_uuid()::text;
      insert into gift_addresses(id,member_id,nick,no,gift_type,receiver,phone,address,note)
        values (gid,m.id,m.nick,'No.'||lpad(m.no::text,4,'0'),p_gift_type,trim(p_receiver),trim(p_phone),trim(p_address),coalesce(p_note,''));
    end if;
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

create or replace function m_delete_gift_address(p_token text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare a record;
  begin
    select * into a from _actor(p_token);
    delete from gift_addresses where id=p_id and (a.is_manager or member_id=a.member_id);
    return jsonb_build_object('ok',true,'snapshot',_snapshot(p_token));
  end;
$$;

-- ============================================================================
-- 观测角（店长录入：粉丝牌排名 / 每月大航海）
-- ============================================================================
create or replace function mgr_upsert_obs(p_token text, p_item jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
  declare v_id text;
  begin
    perform _require_manager(p_token);
    v_id := coalesce(nullif(p_item->>'id',''), 'ob'||gen_random_uuid()::text);
    insert into obs_records(id,kind,month,rank,nick,no,level,val,note,sort)
      values (v_id, coalesce(p_item->>'kind','badge'), coalesce(p_item->>'month',to_char(now() at time zone 'utc','YYYY-MM')),
        coalesce((p_item->>'rank')::int,0), coalesce(p_item->>'nick',''), coalesce(p_item->>'no',''),
        coalesce(p_item->>'level',''), coalesce(p_item->>'val',''), coalesce(p_item->>'note',''),
        coalesce((p_item->>'sort')::int,0))
    on conflict (id) do update set
      kind=excluded.kind, month=excluded.month, rank=excluded.rank, nick=excluded.nick, no=excluded.no,
      level=excluded.level, val=excluded.val, note=excluded.note, sort=excluded.sort;
    return _snapshot(p_token);
  end;
$$;

create or replace function mgr_delete_obs(p_token text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _require_manager(p_token);
  delete from obs_records where id=p_id;
  return _snapshot(p_token);
end;
$$;

-- ============================================================================
-- 授权：仅允许 anon / authenticated 调用上述 RPC；数据表本身无直接访问策略
-- ============================================================================
-- 先撤销所有本项目函数对 PUBLIC 的默认 EXECUTE，再精确授权
do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'request_code','auth_member','get_snapshot','m_set_nick','manager_login','manager_set_pass',
        'm_add_feather','m_checkin','m_create_thread','m_create_reply','m_like_thread',
        'm_delete_thread','m_delete_reply','m_submit_video','m_send_whisper','m_mailbox_msg','m_redeem',
        'mgr_set_settings','mgr_upsert_program','mgr_delete_program','mgr_upsert_journal','mgr_delete_journal',
        'mgr_upsert_recording','mgr_delete_recording','mgr_upsert_captain_item','mgr_delete_captain_item',
        'mgr_reply_whisper','mgr_fulfill_order','mgr_delete_video','mgr_delete_mailbox_msg',
        'm_save_gift_address','m_delete_gift_address','mgr_upsert_obs','mgr_delete_obs'
      )
  loop
    execute 'revoke all on function ' || r.sig || ' from public';
  end loop;
end $$;

-- 内部辅助函数不对客户端开放
revoke all on function _today() from public, anon, authenticated;
revoke all on function _actor(text) from public, anon, authenticated;
revoke all on function _me(text) from public, anon, authenticated;
revoke all on function _require_manager(text) from public, anon, authenticated;
revoke all on function _snapshot(text) from public, anon, authenticated;
revoke all on function m_set_nick(text,text) from public, anon, authenticated;

-- 按函数签名精确授权（覆盖全部重载）
grant execute on function request_code(text) to anon, authenticated;
grant execute on function m_set_nick(text,text) to anon, authenticated;
grant execute on function auth_member(text,text,text) to anon, authenticated;
grant execute on function get_snapshot(text) to anon, authenticated;
grant execute on function manager_login(text) to anon, authenticated;
grant execute on function manager_set_pass(text,text) to anon, authenticated;
grant execute on function m_add_feather(text,text,int,boolean) to anon, authenticated;
grant execute on function m_checkin(text) to anon, authenticated;
grant execute on function m_create_thread(text,text,text,text,jsonb,jsonb) to anon, authenticated;
grant execute on function m_create_reply(text,text,text,jsonb,jsonb) to anon, authenticated;
grant execute on function m_like_thread(text,text) to anon, authenticated;
grant execute on function m_delete_thread(text,text) to anon, authenticated;
grant execute on function m_delete_reply(text,text,text) to anon, authenticated;
grant execute on function m_submit_video(text,text,text,text) to anon, authenticated;
grant execute on function m_send_whisper(text,text) to anon, authenticated;
grant execute on function m_mailbox_msg(text,text) to anon, authenticated;
grant execute on function m_redeem(text,text) to anon, authenticated;
grant execute on function mgr_set_settings(text,jsonb) to anon, authenticated;
grant execute on function mgr_upsert_program(text,jsonb) to anon, authenticated;
grant execute on function mgr_delete_program(text,text) to anon, authenticated;
grant execute on function mgr_upsert_journal(text,jsonb) to anon, authenticated;
grant execute on function mgr_delete_journal(text,text) to anon, authenticated;
grant execute on function mgr_upsert_recording(text,jsonb) to anon, authenticated;
grant execute on function mgr_delete_recording(text,text) to anon, authenticated;
grant execute on function mgr_upsert_captain_item(text,jsonb) to anon, authenticated;
grant execute on function mgr_delete_captain_item(text,text) to anon, authenticated;
grant execute on function mgr_reply_whisper(text,text,text) to anon, authenticated;
grant execute on function mgr_fulfill_order(text,text,boolean) to anon, authenticated;
grant execute on function mgr_delete_video(text,text) to anon, authenticated;
grant execute on function mgr_delete_mailbox_msg(text,text) to anon, authenticated;
grant execute on function m_save_gift_address(text,text,text,text,text,text,text) to anon, authenticated;
grant execute on function m_delete_gift_address(text,text) to anon, authenticated;
grant execute on function mgr_upsert_obs(text,jsonb) to anon, authenticated;
grant execute on function mgr_delete_obs(text,text) to anon, authenticated;

-- ============================================================================
-- Storage：公开媒体桶 forum-media（论坛图片 / 视频）
-- ============================================================================
insert into storage.buckets(id,name,public) values ('forum-media','forum-media',true)
on conflict (id) do nothing;
drop policy if exists "media public read" on storage.objects;
create policy "media public read" on storage.objects for select to anon, authenticated using (bucket_id='forum-media');
drop policy if exists "media anon upload" on storage.objects;
create policy "media anon upload" on storage.objects for insert to anon, authenticated with check (bucket_id='forum-media');
drop policy if exists "media anon delete" on storage.objects;
create policy "media anon delete" on storage.objects for delete to anon, authenticated using (bucket_id='forum-media');

-- ============================================================================
-- 初始种子数据（节目单 / 店长日志 / 公告帖，仅首次执行一次）
-- ============================================================================
insert into programs(id,day,"en",time,title,sub,tag,sort) values
  ('pg5','周一','MON','待定','店长休整 · 节目待定','本周排班待更新，敬请留意店内公告','待定',1),
  ('pg6','周二','TUE','待定','节目待定','本周场次筹备中，店长确认后公布','待定',2),
  ('pg1','周三','WED','20:00','杂谈回 ·「年末感谢祭：碎碎念大清算」','热红酒风味拿铁配 2026 年的坑与糖','杂谈',3),
  ('pg7','周四','THU','待定','节目待定','本周场次筹备中，店长确认后公布','待定',4),
  ('pg2','周五','FRI','21:00','歌回 ·「冬夜点歌台：你点我唱」','点歌券优先兑换，安可曲由店内投票决定','歌回',5),
  ('pg3','周六','SAT','14:00','游戏回 ·「一人恐怖游戏挑战」','弹幕护体计划正式启动','游戏回',6),
  ('pg4','周日','SUN','19:00','创作回 ·「给店长画一套新年新衣」','采纳的设定会挂进 Maison d’Aube 的画廊','绘图杂谈',7)
on conflict (id) do nothing;

insert into journal(id,no,date,title,body,mood,sort) values
  ('jn1','NO.0101','2027.01.01 ☀ 晴','元旦的第一杯热美式','跨年直播熬到凌晨四点，嗓子有点哑，但满屏的「新年快乐」比咖啡还提神。把新年节目单贴上了墙，周五歌回的歌单已就位，记得来点歌。','像刚拉花成功的拿铁',3),
  ('jn2','NO.1231','2026.12.31 ❄ 雪','跨年夜，店里不打烊','和大家一起倒数，弹幕刷得比咖啡机出蒸汽还快。有人点了《夜曲》，有人喊安可，我都唱了。明年也请多指教，你们就是这间屋子的暖气。','热牛奶冒泡的那种暖',2),
  ('jn3','NO.1230','2026.12.30 🌧 小雨','进货日与新杯子','挑了新一季的杯子，选了一只奶白色的，像清晨的 Maison d’Aube。顺便囤了埃塞俄比亚的新豆子，下周杂谈回泡给大家喝。','雨天适合磨豆子',1)
on conflict (id) do nothing;

insert into threads(id,cat,nick,is_manager,title,body,likes,created_at) values
  ('t_notice','notice','店长',true,'Maison d’Aube 正式开门营业','本周节目单已贴出，羽毛积分与点单同步上线。攒满 150 根羽毛，我现实中真的请你喝一杯。',88,now()-interval '26 hours')
on conflict (id) do nothing;

-- 完成
select 'Maison d’Aube schema ready' as status;
