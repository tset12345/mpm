-- 026: 클라이언트 역할(anon, authenticated)의 public 테이블 권한 회수
--
-- 배경: PostgreSQL 2026-11 보안 릴리스(18.7/17.12/16.16/15.20/14.25)의 RLS 우회 취약점은
--   INSERT ... ON CONFLICT DO UPDATE를 반복해 RLS를 무시하고 행을 읽는다. 전제 조건은
--   그 테이블에 INSERT·UPDATE·SELECT 권한이 있는 것이다.
-- 현황(2026-11-16 실측): 공개 anon 키로 13개 테이블 조회 시 모두 200 + 빈 배열
--   → anon이 테이블 권한을 갖고 있고 RLS만 막고 있다.
-- 근거: MPM·ARA 백엔드는 service_role 키만 쓰고, MPM 프론트·ARA 프론트·AMPM은
--   Supabase 테이블을 직접 조회하지 않는다(MPM 프론트는 로그인에만 supabase-js 사용).
--   따라서 anon·authenticated의 테이블 권한은 쓰는 곳이 없다.
-- 효과: PostgreSQL 패치 적용 여부와 상관없이 위 취약점의 전제 조건을 없앤다.
--   RLS가 실수로 꺼져도 클라이언트 키로는 읽을 수 없게 된다(이중 방어).
-- 영향 없음: Supabase 로그인(auth 스키마), service_role을 쓰는 백엔드.
-- 재실행 안전: REVOKE는 여러 번 실행해도 결과가 같다.

-- ① 실행 전 확인 (읽기 전용) ─────────────────────────────────────────────
SELECT grantee, table_name,
       string_agg(privilege_type, ',' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE table_schema = 'public' AND grantee IN ('anon', 'authenticated')
GROUP BY grantee, table_name
ORDER BY table_name, grantee;

-- ② 권한 회수 ───────────────────────────────────────────────────────────
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;

-- 앞으로 이 역할(postgres)로 만드는 테이블·시퀀스에도 자동 부여되지 않게 한다
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES    FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated;

-- ③ 실행 후 확인: 결과가 0행이어야 한다 ──────────────────────────────────
SELECT grantee, table_name, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public' AND grantee IN ('anon', 'authenticated');
