-- =====================================================================
-- Gym Membership Database
-- Course      : Database Systems, NUIST
-- Author      : Nemakonde Vals Tichaona
-- GitHub      : runtime-er
-- Platform    : MySQL 8.0 (8.0.16 or later, CHECK constraints are used)
-- How to load : mysql -u root -p < gym_membership.sql
--               or open the file in MySQL Workbench / Navicat and run it
-- WARNING     : the script drops and recreates the database gym_membership
-- =====================================================================

DROP DATABASE IF EXISTS gym_membership;
CREATE DATABASE gym_membership
  DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE gym_membership;
SET SQL_SAFE_UPDATES = 0;   -- Workbench would otherwise refuse the CASE update in part 6

-- ---------------------------------------------------------------------
-- 1. DATA DEFINITION: eleven relations
-- ---------------------------------------------------------------------

CREATE TABLE branch (
  branch_id    INT          NOT NULL AUTO_INCREMENT,
  branch_name  VARCHAR(50)  NOT NULL,
  district     VARCHAR(40)  NOT NULL,
  phone        VARCHAR(20)  NOT NULL,
  opened_on    DATE         NOT NULL,
  PRIMARY KEY (branch_id),
  UNIQUE KEY uk_branch_name (branch_name)
);

CREATE TABLE membership_plan (
  plan_id          INT           NOT NULL AUTO_INCREMENT,
  plan_name        VARCHAR(40)   NOT NULL,
  duration_months  INT           NOT NULL,
  price            DECIMAL(8,2)  NOT NULL,
  includes_classes BOOLEAN       NOT NULL,
  PRIMARY KEY (plan_id),
  UNIQUE KEY uk_plan_name (plan_name),
  CONSTRAINT ck_plan_duration CHECK (duration_months BETWEEN 1 AND 36),
  CONSTRAINT ck_plan_price    CHECK (price > 0)
);

CREATE TABLE member (
  member_id   INT           NOT NULL AUTO_INCREMENT,
  full_name   VARCHAR(80)   NOT NULL,
  gender      ENUM('F','M') NULL,
  birth_date  DATE          NOT NULL,
  phone       VARCHAR(20)   NOT NULL,
  email       VARCHAR(100)  NULL,
  branch_id   INT           NOT NULL,      -- home branch
  joined_on   DATE          NOT NULL,
  PRIMARY KEY (member_id),
  UNIQUE KEY uk_member_phone (phone),
  UNIQUE KEY uk_member_email (email),
  CONSTRAINT fk_member_branch FOREIGN KEY (branch_id) REFERENCES branch (branch_id),
  CONSTRAINT ck_member_dates  CHECK (birth_date < joined_on)
);

CREATE TABLE membership (
  membership_id INT          NOT NULL AUTO_INCREMENT,
  member_id     INT          NOT NULL,
  plan_id       INT          NOT NULL,
  start_date    DATE         NOT NULL,
  end_date      DATE         NOT NULL,     -- first day NOT covered
  agreed_price  DECIMAL(8,2) NOT NULL,     -- price on the day of sale
  status        ENUM('active','frozen','cancelled') NOT NULL DEFAULT 'active',
  PRIMARY KEY (membership_id),
  CONSTRAINT fk_membership_member FOREIGN KEY (member_id) REFERENCES member (member_id),
  CONSTRAINT fk_membership_plan   FOREIGN KEY (plan_id)   REFERENCES membership_plan (plan_id),
  CONSTRAINT ck_membership_dates  CHECK (end_date > start_date),
  CONSTRAINT ck_membership_price  CHECK (agreed_price >= 0)
);

CREATE TABLE payment (
  payment_id    INT          NOT NULL AUTO_INCREMENT,
  membership_id INT          NOT NULL,
  paid_at       DATETIME     NOT NULL,
  amount        DECIMAL(8,2) NOT NULL,
  method        ENUM('wechat','alipay','card','cash') NOT NULL,
  PRIMARY KEY (payment_id),
  CONSTRAINT fk_payment_membership FOREIGN KEY (membership_id) REFERENCES membership (membership_id),
  CONSTRAINT ck_payment_amount CHECK (amount > 0)
);

CREATE TABLE trainer (
  trainer_id INT         NOT NULL AUTO_INCREMENT,
  full_name  VARCHAR(80) NOT NULL,
  phone      VARCHAR(20) NOT NULL,
  branch_id  INT         NOT NULL,         -- branch that employs the trainer
  hired_on   DATE        NOT NULL,
  PRIMARY KEY (trainer_id),
  UNIQUE KEY uk_trainer_phone (phone),
  CONSTRAINT fk_trainer_branch FOREIGN KEY (branch_id) REFERENCES branch (branch_id)
);

CREATE TABLE class_type (
  type_id      INT         NOT NULL AUTO_INCREMENT,
  type_name    VARCHAR(40) NOT NULL,
  difficulty   ENUM('easy','medium','hard') NOT NULL,
  duration_min INT         NOT NULL,
  PRIMARY KEY (type_id),
  UNIQUE KEY uk_type_name (type_name),
  CONSTRAINT ck_type_duration CHECK (duration_min BETWEEN 15 AND 180)
);

CREATE TABLE trainer_qualification (
  trainer_id   INT  NOT NULL,
  type_id      INT  NOT NULL,
  certified_on DATE NOT NULL,
  PRIMARY KEY (trainer_id, type_id),
  CONSTRAINT fk_qual_trainer FOREIGN KEY (trainer_id) REFERENCES trainer (trainer_id),
  CONSTRAINT fk_qual_type    FOREIGN KEY (type_id)    REFERENCES class_type (type_id)
);

CREATE TABLE class_session (
  session_id INT      NOT NULL AUTO_INCREMENT,
  trainer_id INT      NOT NULL,
  type_id    INT      NOT NULL,
  branch_id  INT      NOT NULL,
  start_at   DATETIME NOT NULL,
  capacity   INT      NOT NULL,
  PRIMARY KEY (session_id),
  UNIQUE KEY uk_session_trainer_time (trainer_id, start_at),
  -- composite key: only a trainer qualified for the type can teach it
  CONSTRAINT fk_session_qual   FOREIGN KEY (trainer_id, type_id)
             REFERENCES trainer_qualification (trainer_id, type_id),
  CONSTRAINT fk_session_branch FOREIGN KEY (branch_id) REFERENCES branch (branch_id),
  CONSTRAINT ck_session_capacity CHECK (capacity BETWEEN 1 AND 60)
);

CREATE TABLE booking (
  session_id INT      NOT NULL,
  member_id  INT      NOT NULL,
  booked_at  DATETIME NOT NULL,
  status     ENUM('booked','attended','no_show','cancelled') NOT NULL DEFAULT 'booked',
  PRIMARY KEY (session_id, member_id),
  CONSTRAINT fk_booking_session FOREIGN KEY (session_id) REFERENCES class_session (session_id),
  CONSTRAINT fk_booking_member  FOREIGN KEY (member_id)  REFERENCES member (member_id)
);

CREATE TABLE check_in (
  checkin_id INT      NOT NULL AUTO_INCREMENT,
  member_id  INT      NOT NULL,
  branch_id  INT      NOT NULL,
  entered_at DATETIME NOT NULL,
  left_at    DATETIME NULL,                -- null while the member is inside
  PRIMARY KEY (checkin_id),
  CONSTRAINT fk_checkin_member FOREIGN KEY (member_id) REFERENCES member (member_id),
  CONSTRAINT fk_checkin_branch FOREIGN KEY (branch_id) REFERENCES branch (branch_id),
  CONSTRAINT ck_checkin_times CHECK (left_at IS NULL OR left_at > entered_at)
);

-- ---------------------------------------------------------------------
-- 2. SECONDARY INDEXES (their effect is measured in the report)
-- ---------------------------------------------------------------------
CREATE INDEX idx_member_name         ON member (full_name);
CREATE INDEX idx_payment_time        ON payment (paid_at, amount);
CREATE INDEX idx_session_branch_time ON class_session (branch_id, start_at);
CREATE INDEX idx_checkin_branch_time ON check_in (branch_id, entered_at);
CREATE INDEX idx_checkin_member_time ON check_in (member_id, entered_at);

-- ---------------------------------------------------------------------
-- 3. TRIGGERS AND PROCEDURES: rules that keys and checks cannot express
-- ---------------------------------------------------------------------
DELIMITER $$

-- A member may not hold two overlapping memberships.
CREATE TRIGGER trg_membership_no_overlap
BEFORE INSERT ON membership
FOR EACH ROW
BEGIN
  IF NEW.status <> 'cancelled' AND EXISTS (
       SELECT * FROM membership AS m
       WHERE m.member_id = NEW.member_id AND m.status <> 'cancelled'
         AND m.start_date < NEW.end_date AND NEW.start_date < m.end_date) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Member already holds a membership in this period';
  END IF;
END$$

-- Shared by both booking triggers. Locks the session row, so that two
-- customers cannot take the last place at the same time.
CREATE PROCEDURE check_booking(IN p_session INT, IN p_member INT)
BEGIN
  DECLARE v_capacity INT;
  DECLARE v_start    DATETIME;
  DECLARE v_taken    INT;

  SELECT capacity, start_at INTO v_capacity, v_start
  FROM class_session WHERE session_id = p_session FOR UPDATE;

  IF v_capacity IS NOT NULL THEN      -- unknown session: left to the foreign key
    IF NOT EXISTS (
         SELECT * FROM membership AS m, membership_plan AS p
         WHERE m.plan_id = p.plan_id AND m.member_id = p_member
           AND m.status = 'active' AND p.includes_classes
           AND m.start_date <= DATE(v_start) AND DATE(v_start) < m.end_date) THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No active membership with classes on this date';
    END IF;

    SELECT COUNT(*) INTO v_taken
    FROM booking WHERE session_id = p_session AND status <> 'cancelled'
    LOCK IN SHARE MODE;

    IF v_taken >= v_capacity THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Class session is full';
    END IF;
  END IF;
END$$

CREATE TRIGGER trg_booking_insert
BEFORE INSERT ON booking
FOR EACH ROW
BEGIN
  IF NEW.status <> 'cancelled' THEN
    CALL check_booking(NEW.session_id, NEW.member_id);
  END IF;
END$$

-- Re-activating a cancelled booking needs a free place as well.
CREATE TRIGGER trg_booking_update
BEFORE UPDATE ON booking
FOR EACH ROW
BEGIN
  IF OLD.status = 'cancelled' AND NEW.status <> 'cancelled' THEN
    CALL check_booking(NEW.session_id, NEW.member_id);
  END IF;
END$$

-- Sells a membership: both rows are stored, or neither of them is.
CREATE PROCEDURE sell_membership(IN p_member INT, IN p_plan INT, IN p_start DATE,
                                 IN p_paid DECIMAL(8,2), IN p_method VARCHAR(10))
BEGIN
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;
  INSERT INTO membership (member_id, plan_id, start_date, end_date, agreed_price)
  SELECT p_member, plan_id, p_start,
         DATE_ADD(p_start, INTERVAL duration_months MONTH), price
  FROM membership_plan WHERE plan_id = p_plan;

  IF ROW_COUNT() = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown membership plan';
  END IF;

  INSERT INTO payment (membership_id, paid_at, amount, method)
  VALUES (LAST_INSERT_ID(), TIMESTAMP(p_start, '10:00:00'), p_paid, p_method);
  COMMIT;
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- 4. VIEWS
-- ---------------------------------------------------------------------

-- Hides birth date, phone and email from staff who do not need them.
CREATE VIEW member_directory AS
SELECT member_id, full_name, branch_id, joined_on
FROM member;

-- Simple updatable view; the check option keeps new rows inside the view.
CREATE VIEW pukou_member AS
SELECT member_id, full_name, birth_date, phone, branch_id, joined_on
FROM member
WHERE branch_id = 1
WITH CHECK OPTION;

-- Places taken in every session, including sessions nobody has booked.
CREATE VIEW session_occupancy AS
SELECT s.session_id, t.type_name, b.branch_name, s.start_at, s.capacity,
       COUNT(k.member_id) AS places_taken
FROM class_session AS s
     INNER JOIN class_type AS t ON s.type_id = t.type_id
     INNER JOIN branch AS b     ON s.branch_id = b.branch_id
     LEFT OUTER JOIN booking AS k
            ON s.session_id = k.session_id AND k.status <> 'cancelled'
GROUP BY s.session_id, t.type_name, b.branch_name, s.start_at, s.capacity;

-- Income by home branch and month.
CREATE VIEW branch_revenue AS
SELECT b.branch_name, DATE_FORMAT(p.paid_at, '%Y-%m') AS month,
       COUNT(*) AS payments, SUM(p.amount) AS revenue
FROM payment AS p, membership AS ms, member AS m, branch AS b
WHERE p.membership_id = ms.membership_id
  AND ms.member_id = m.member_id AND m.branch_id = b.branch_id
GROUP BY b.branch_name, month;

-- ---------------------------------------------------------------------
-- 5. SAMPLE DATA (all people are fictional)
-- ---------------------------------------------------------------------
INSERT INTO branch (branch_id, branch_name, district, phone, opened_on) VALUES
  (1, 'Pukou', 'Pukou District', '025-5550-0101', '2023-03-01'),
  (2, 'Gulou', 'Gulou District', '025-5550-0102', '2024-05-10'),
  (3, 'Jiangning', 'Jiangning District', '025-5550-0103', '2025-02-20');

INSERT INTO membership_plan (plan_id, plan_name, duration_months, price, includes_classes) VALUES
  (1, 'Monthly Basic', 1, 199.0, FALSE),
  (2, 'Quarterly Standard', 3, 549.0, TRUE),
  (3, 'Annual Standard', 12, 1899.0, TRUE),
  (4, 'Annual Premium', 12, 2899.0, TRUE);

INSERT INTO member (member_id, full_name, gender, birth_date, phone, email, branch_id, joined_on) VALUES
  (1, 'Li Wei', 'M', '2005-03-13', '13887366946', 'li.wei@example.com', 1, '2026-01-25'),
  (2, 'Zhang Min', 'F', '1993-01-17', '13828816302', 'zhang.min@example.com', 1, '2026-01-28'),
  (3, 'Tendai Moyo', 'M', '1977-04-03', '13873960310', 'tendai.moyo@example.com', 1, '2026-01-28'),
  (4, 'Chen Jie', 'F', '1995-11-19', '13808302983', 'chen.jie@example.com', 3, '2026-10-08'),
  (5, 'Rudo Ncube', 'F', '1982-01-18', '13817874421', 'rudo.ncube@example.com', 1, '2026-01-08'),
  (6, 'Wang Hao', 'M', '1978-10-10', '13875196458', 'wang.hao@example.com', 3, '2026-11-26'),
  (7, 'Amina Yusuf', 'F', '1993-11-07', '13849982352', 'amina.yusuf@example.com', 2, '2026-02-11'),
  (8, 'Liu Yang', 'M', '1976-10-07', '13866627625', 'liu.yang@example.com', 1, '2026-02-10'),
  (9, 'Farai Dube', 'M', '1989-10-15', '13848530762', NULL, 2, '2026-10-11'),
  (10, 'Sun Lei', 'M', '1999-04-03', '13877097845', 'sun.lei@example.com', 1, '2026-02-18'),
  (11, 'Zhao Ting', 'F', '1998-08-10', '13881733095', 'zhao.ting@example.com', 2, '2026-11-26'),
  (12, 'Kwame Mensah', 'M', '1999-06-05', '13865627516', 'kwame.mensah@example.com', 3, '2026-01-15'),
  (13, 'Huang Yu', 'F', '1992-10-26', '13842110478', 'huang.yu@example.com', 2, '2026-02-22'),
  (14, 'Nyasha Sibanda', 'F', '1990-10-26', '13861230843', 'nyasha.sibanda@example.com', 1, '2026-10-20'),
  (15, 'Xu Fang', 'F', '1990-12-22', '13808724149', 'xu.fang@example.com', 2, '2026-01-22'),
  (16, 'Ivan Petrov', 'M', '1996-08-10', '13896184154', NULL, 3, '2026-11-26'),
  (17, 'Ma Chao', 'M', '2005-08-12', '13822555071', 'ma.chao@example.com', 1, '2026-01-06'),
  (18, 'Grace Banda', 'F', '1981-05-05', '13899101455', 'grace.banda@example.com', 3, '2026-10-02'),
  (19, 'Gao Ning', 'F', '1987-07-16', '13810815439', 'gao.ning@example.com', 2, '2026-01-20'),
  (20, 'Omar Hassan', 'M', '1983-03-27', '13857783637', 'omar.hassan@example.com', 3, '2026-02-09');

INSERT INTO membership (membership_id, member_id, plan_id, start_date, end_date, agreed_price, status) VALUES
  (1, 1, 3, '2026-01-25', '2027-01-25', 1899.0, 'active'),
  (2, 2, 4, '2026-01-28', '2027-01-28', 2899.0, 'active'),
  (3, 3, 3, '2026-01-28', '2027-01-28', 1899.0, 'active'),
  (4, 4, 2, '2026-10-08', '2027-01-08', 549.0, 'active'),
  (5, 5, 3, '2026-01-08', '2027-01-08', 1899.0, 'active'),
  (6, 6, 1, '2026-11-26', '2026-12-26', 199.0, 'active'),
  (7, 7, 4, '2026-02-11', '2027-02-11', 2899.0, 'active'),
  (8, 8, 3, '2026-02-10', '2027-02-10', 1899.0, 'active'),
  (9, 9, 2, '2026-10-11', '2027-01-11', 549.0, 'active'),
  (10, 10, 3, '2026-02-18', '2027-02-18', 1899.0, 'active'),
  (11, 11, 1, '2026-11-26', '2026-12-26', 199.0, 'active'),
  (12, 12, 3, '2026-01-15', '2027-01-15', 1899.0, 'active'),
  (13, 13, 4, '2026-02-22', '2027-02-22', 2899.0, 'active'),
  (14, 14, 2, '2026-10-20', '2027-01-20', 549.0, 'active'),
  (15, 15, 3, '2026-01-22', '2027-01-22', 1899.0, 'frozen'),
  (16, 16, 1, '2026-11-26', '2026-12-26', 199.0, 'active'),
  (17, 17, 3, '2026-01-06', '2027-01-06', 1899.0, 'active'),
  (18, 18, 2, '2026-10-02', '2027-01-02', 549.0, 'active'),
  (19, 19, 3, '2026-01-20', '2027-01-20', 1899.0, 'active'),
  (20, 20, 4, '2026-02-09', '2027-02-09', 2899.0, 'active');

INSERT INTO payment (payment_id, membership_id, paid_at, amount, method) VALUES
  (1, 1, '2026-01-25 09:04:00', 1899.0, 'wechat'),
  (2, 2, '2026-01-28 09:05:00', 2899.0, 'cash'),
  (3, 3, '2026-01-28 15:03:00', 1899.0, 'wechat'),
  (4, 4, '2026-10-08 18:37:00', 549.0, 'cash'),
  (5, 5, '2026-01-08 13:26:00', 1899.0, 'alipay'),
  (6, 6, '2026-11-26 19:11:00', 199.0, 'wechat'),
  (7, 7, '2026-02-11 10:35:00', 1450.0, 'wechat'),
  (8, 8, '2026-02-10 19:34:00', 1899.0, 'cash'),
  (9, 9, '2026-10-11 13:15:00', 549.0, 'alipay'),
  (10, 10, '2026-02-18 13:33:00', 1899.0, 'cash'),
  (11, 11, '2026-11-26 10:07:00', 199.0, 'cash'),
  (12, 12, '2026-01-15 15:02:00', 900.0, 'wechat'),
  (13, 13, '2026-02-22 14:44:00', 2899.0, 'card'),
  (14, 14, '2026-10-20 10:53:00', 549.0, 'wechat'),
  (15, 15, '2026-01-22 09:46:00', 1899.0, 'card'),
  (16, 16, '2026-11-26 15:56:00', 199.0, 'card'),
  (17, 17, '2026-01-06 18:07:00', 1899.0, 'cash'),
  (18, 19, '2026-01-20 11:28:00', 1899.0, 'cash'),
  (19, 20, '2026-02-09 17:17:00', 2899.0, 'cash'),
  (20, 7, '2026-07-01 12:15:00', 1449.0, 'card');

INSERT INTO trainer (trainer_id, full_name, phone, branch_id, hired_on) VALUES
  (1, 'Zhou Qiang', '13900000001', 1, '2023-03-01'),
  (2, 'Lin Xia', '13900000002', 1, '2023-08-15'),
  (3, 'David Osei', '13900000003', 2, '2024-05-10'),
  (4, 'He Jing', '13900000004', 2, '2024-09-01'),
  (5, 'Maria Silva', '13900000005', 3, '2025-02-20'),
  (6, 'Tang Bo', '13900000006', 3, '2025-03-12');

INSERT INTO class_type (type_id, type_name, difficulty, duration_min) VALUES
  (1, 'Yoga', 'easy', 60),
  (2, 'Spinning', 'medium', 45),
  (3, 'Boxing', 'hard', 60),
  (4, 'Pilates', 'easy', 50),
  (5, 'HIIT', 'hard', 30);

INSERT INTO trainer_qualification (trainer_id, type_id, certified_on) VALUES
  (1, 3, '2022-04-10'),
  (1, 5, '2022-06-10'),
  (2, 1, '2022-03-10'),
  (2, 4, '2022-09-10'),
  (3, 2, '2022-07-10'),
  (3, 5, '2022-04-10'),
  (4, 1, '2022-05-10'),
  (4, 2, '2022-09-10'),
  (4, 4, '2022-05-10'),
  (5, 1, '2022-06-10'),
  (5, 4, '2022-09-10'),
  (6, 3, '2022-07-10'),
  (6, 5, '2022-07-10');

INSERT INTO class_session (session_id, trainer_id, type_id, branch_id, start_at, capacity) VALUES
  (1, 2, 1, 1, '2026-12-01 09:00:00', 12),
  (2, 1, 3, 1, '2026-12-02 19:00:00', 4),
  (3, 3, 2, 2, '2026-12-03 18:00:00', 10),
  (4, 4, 4, 2, '2026-12-05 10:00:00', 12),
  (5, 1, 5, 1, '2026-12-06 20:00:00', 15),
  (6, 5, 1, 3, '2026-12-08 09:00:00', 12),
  (7, 6, 3, 3, '2026-12-09 19:00:00', 8),
  (8, 4, 1, 2, '2026-12-10 09:00:00', 12),
  (9, 3, 5, 2, '2026-12-12 20:00:00', 15),
  (10, 2, 4, 1, '2026-12-13 10:00:00', 12),
  (11, 5, 4, 3, '2026-12-15 10:00:00', 12),
  (12, 6, 5, 3, '2026-12-16 20:00:00', 15),
  (13, 4, 2, 2, '2026-12-17 18:00:00', 10),
  (14, 2, 1, 1, '2026-12-22 09:00:00', 4),
  (15, 1, 3, 1, '2026-12-23 19:00:00', 8);

INSERT INTO booking (session_id, member_id, booked_at, status) VALUES
  (1, 3, '2026-11-28 08:00:00', 'attended'),
  (2, 3, '2026-11-29 15:00:00', 'attended'),
  (3, 3, '2026-11-30 13:00:00', 'attended'),
  (4, 3, '2026-12-04 05:00:00', 'attended'),
  (5, 3, '2026-12-05 15:00:00', 'attended'),
  (1, 17, '2026-11-28 06:00:00', 'attended'),
  (1, 9, '2026-11-28 06:00:00', 'attended'),
  (1, 5, '2026-11-30 03:00:00', 'attended'),
  (1, 4, '2026-11-28 06:00:00', 'attended'),
  (2, 1, '2026-12-01 12:00:00', 'attended'),
  (2, 12, '2026-11-30 19:00:00', 'attended'),
  (2, 14, '2026-12-01 15:00:00', 'attended'),
  (3, 4, '2026-12-01 14:00:00', 'attended'),
  (3, 9, '2026-12-02 13:00:00', 'attended'),
  (4, 4, '2026-12-03 05:00:00', 'no_show'),
  (4, 18, '2026-12-03 09:00:00', 'no_show'),
  (4, 13, '2026-12-04 09:00:00', 'no_show'),
  (4, 14, '2026-12-04 03:00:00', 'attended'),
  (5, 20, '2026-12-05 15:00:00', 'attended'),
  (5, 19, '2026-12-05 13:00:00', 'attended'),
  (5, 17, '2026-12-03 20:00:00', 'attended'),
  (5, 13, '2026-12-04 15:00:00', 'attended'),
  (5, 9, '2026-12-03 19:00:00', 'attended'),
  (6, 1, '2026-12-05 08:00:00', 'attended'),
  (6, 5, '2026-12-06 06:00:00', 'attended'),
  (6, 2, '2026-12-06 07:00:00', 'attended'),
  (6, 19, '2026-12-06 04:00:00', 'attended'),
  (6, 12, '2026-12-07 03:00:00', 'attended'),
  (7, 1, '2026-12-07 13:00:00', 'attended'),
  (7, 14, '2026-12-06 18:00:00', 'attended'),
  (8, 8, '2026-12-07 07:00:00', 'attended'),
  (8, 14, '2026-12-09 07:00:00', 'attended'),
  (9, 14, '2026-12-11 18:00:00', 'no_show'),
  (9, 9, '2026-12-09 13:00:00', 'attended'),
  (9, 4, '2026-12-09 18:00:00', 'attended'),
  (10, 12, '2026-12-10 03:00:00', 'attended'),
  (10, 2, '2026-12-10 05:00:00', 'attended'),
  (10, 19, '2026-12-12 08:00:00', 'attended'),
  (10, 20, '2026-12-12 10:00:00', 'attended'),
  (11, 4, '2026-12-12 09:00:00', 'no_show'),
  (11, 2, '2026-12-12 08:00:00', 'attended'),
  (12, 12, '2026-12-14 17:00:00', 'attended'),
  (12, 18, '2026-12-15 20:00:00', 'attended'),
  (12, 4, '2026-12-14 17:00:00', 'attended'),
  (12, 13, '2026-12-14 17:00:00', 'attended'),
  (13, 18, '2026-12-14 13:00:00', 'cancelled'),
  (13, 13, '2026-12-15 12:00:00', 'attended'),
  (13, 1, '2026-12-16 18:00:00', 'attended'),
  (14, 1, '2026-12-19 04:00:00', 'booked'),
  (14, 2, '2026-12-19 10:02:00', 'booked'),
  (14, 5, '2026-12-19 07:00:00', 'booked');

INSERT INTO check_in (checkin_id, member_id, branch_id, entered_at, left_at) VALUES
  (1, 3, 1, '2026-11-20 07:08:00', '2026-11-20 07:56:00'),
  (2, 2, 1, '2026-11-20 07:46:00', '2026-11-20 08:45:00'),
  (3, 18, 3, '2026-11-21 10:12:00', '2026-11-21 10:59:00'),
  (4, 19, 2, '2026-11-21 13:01:00', '2026-11-21 14:56:00'),
  (5, 5, 1, '2026-11-21 15:45:00', '2026-11-21 16:34:00'),
  (6, 1, 1, '2026-11-22 11:52:00', '2026-11-22 13:18:00'),
  (7, 8, 1, '2026-11-22 16:33:00', '2026-11-22 18:32:00'),
  (8, 2, 1, '2026-11-22 17:53:00', '2026-11-22 19:32:00'),
  (9, 17, 1, '2026-11-22 18:47:00', '2026-11-22 19:31:00'),
  (10, 3, 1, '2026-11-23 19:14:00', '2026-11-23 19:59:00'),
  (11, 18, 3, '2026-11-24 15:32:00', '2026-11-24 17:03:00'),
  (12, 9, 2, '2026-11-27 18:48:00', '2026-11-27 20:46:00'),
  (13, 3, 1, '2026-11-28 07:40:00', '2026-11-28 08:48:00'),
  (14, 3, 1, '2026-11-28 07:51:00', '2026-11-28 09:20:00'),
  (15, 9, 2, '2026-11-28 07:57:00', '2026-11-28 09:06:00'),
  (16, 17, 2, '2026-11-29 18:13:00', '2026-11-29 19:13:00'),
  (17, 5, 1, '2026-11-29 18:39:00', '2026-11-29 19:19:00'),
  (18, 1, 2, '2026-11-30 15:26:00', '2026-11-30 17:20:00'),
  (19, 7, 2, '2026-12-01 09:00:00', '2026-12-01 09:45:00'),
  (20, 6, 3, '2026-12-01 11:28:00', '2026-12-01 12:49:00'),
  (21, 5, 1, '2026-12-02 12:03:00', '2026-12-02 12:39:00'),
  (22, 17, 1, '2026-12-02 12:26:00', '2026-12-02 13:41:00'),
  (23, 1, 1, '2026-12-02 12:33:00', '2026-12-02 14:13:00'),
  (24, 20, 3, '2026-12-02 19:20:00', '2026-12-02 20:58:00'),
  (25, 8, 1, '2026-12-03 08:13:00', '2026-12-03 09:03:00'),
  (26, 5, 1, '2026-12-03 08:25:00', '2026-12-03 09:09:00'),
  (27, 6, 3, '2026-12-04 07:11:00', '2026-12-04 08:25:00'),
  (28, 5, 2, '2026-12-04 10:47:00', '2026-12-04 12:24:00'),
  (29, 6, 3, '2026-12-04 12:51:00', '2026-12-04 13:58:00'),
  (30, 17, 1, '2026-12-04 15:01:00', '2026-12-04 15:44:00'),
  (31, 16, 3, '2026-12-04 15:41:00', '2026-12-04 17:20:00'),
  (32, 17, 1, '2026-12-05 10:59:00', '2026-12-05 12:58:00'),
  (33, 5, 1, '2026-12-05 16:46:00', '2026-12-05 17:28:00'),
  (34, 10, 1, '2026-12-06 19:13:00', '2026-12-06 20:52:00'),
  (35, 5, 1, '2026-12-07 15:36:00', '2026-12-07 16:52:00'),
  (36, 17, 1, '2026-12-07 19:30:00', '2026-12-07 20:36:00'),
  (37, 10, 1, '2026-12-09 10:44:00', '2026-12-09 12:17:00'),
  (38, 3, 1, '2026-12-09 20:14:00', '2026-12-09 21:04:00'),
  (39, 17, 1, '2026-12-10 13:46:00', '2026-12-10 15:25:00'),
  (40, 3, 1, '2026-12-10 18:56:00', '2026-12-10 19:51:00'),
  (41, 18, 3, '2026-12-11 10:31:00', '2026-12-11 12:04:00'),
  (42, 14, 1, '2026-12-11 14:34:00', '2026-12-11 15:59:00'),
  (43, 5, 1, '2026-12-12 17:42:00', '2026-12-12 18:49:00'),
  (44, 3, 1, '2026-12-13 12:01:00', '2026-12-13 13:34:00'),
  (45, 11, 2, '2026-12-13 12:15:00', '2026-12-13 13:29:00'),
  (46, 3, 1, '2026-12-13 15:57:00', '2026-12-13 17:56:00'),
  (47, 6, 3, '2026-12-15 07:49:00', '2026-12-15 08:46:00'),
  (48, 11, 2, '2026-12-15 15:38:00', '2026-12-15 16:48:00'),
  (49, 19, 3, '2026-12-15 18:43:00', '2026-12-15 19:47:00'),
  (50, 5, 2, '2026-12-16 13:54:00', '2026-12-16 15:20:00'),
  (51, 13, 2, '2026-12-16 14:35:00', '2026-12-16 15:12:00'),
  (52, 11, 2, '2026-12-17 15:33:00', '2026-12-17 16:21:00'),
  (53, 6, 3, '2026-12-17 20:14:00', '2026-12-17 21:44:00'),
  (54, 17, 1, '2026-12-18 11:59:00', '2026-12-18 12:59:00'),
  (55, 5, 1, '2026-12-19 15:48:00', NULL);

-- ---------------------------------------------------------------------
-- 6. SAMPLE QUERIES (the ones discussed in the report)
-- ---------------------------------------------------------------------

-- Q1 Join: members of the Pukou branch who bought an annual plan
SELECT m.full_name, p.plan_name, ms.start_date, ms.end_date
FROM member AS m, membership AS ms, membership_plan AS p, branch AS b
WHERE m.member_id = ms.member_id AND ms.plan_id = p.plan_id
  AND m.branch_id = b.branch_id
  AND b.branch_name = 'Pukou' AND p.duration_months = 12
ORDER BY m.full_name;

-- Q2 Outer join with null handling: money still owed on each membership
SELECT m.full_name, ms.membership_id, ms.agreed_price,
       COALESCE(SUM(p.amount), 0) AS paid,
       ms.agreed_price - COALESCE(SUM(p.amount), 0) AS owed
FROM member AS m
     INNER JOIN membership AS ms    ON m.member_id = ms.member_id
     LEFT OUTER JOIN payment AS p   ON ms.membership_id = p.membership_id
WHERE ms.status <> 'cancelled'
GROUP BY m.full_name, ms.membership_id, ms.agreed_price
HAVING owed > 0
ORDER BY owed DESC;

-- Q3 Division: members who have attended every type of class
SELECT m.full_name
FROM member AS m
WHERE NOT EXISTS (
  SELECT * FROM class_type AS t
  WHERE NOT EXISTS (
    SELECT * FROM booking AS k, class_session AS s
    WHERE k.session_id = s.session_id AND k.member_id = m.member_id
      AND s.type_id = t.type_id AND k.status = 'attended'));

-- Q4 WITH clause: branches with more visits than the average branch
WITH branch_total (branch_name, visits) AS (
  SELECT b.branch_name, COUNT(*)
  FROM check_in AS c, branch AS b
  WHERE c.branch_id = b.branch_id
  GROUP BY b.branch_name),
branch_avg (visits) AS (
  SELECT AVG(visits) FROM branch_total)
SELECT branch_total.branch_name, branch_total.visits
FROM branch_total, branch_avg
WHERE branch_total.visits > branch_avg.visits;

-- Q5 Set membership: members who have never booked a class
SELECT full_name FROM member
WHERE member_id NOT IN (SELECT member_id FROM booking)
ORDER BY full_name;

-- Q6 Set comparison: plans dearer than every plan without classes
SELECT plan_name, price FROM membership_plan
WHERE price > ALL (SELECT price FROM membership_plan WHERE NOT includes_classes);

-- Q7 Group by and having: class types with average attendance above two
SELECT type_name, AVG(places_taken) AS average_places
FROM session_occupancy
GROUP BY type_name
HAVING AVG(places_taken) > 2
ORDER BY average_places DESC;

-- Q8 Conditional update with CASE, rolled back so the data stay unchanged
START TRANSACTION;
UPDATE membership_plan
SET price = CASE WHEN duration_months >= 12 THEN price * 1.03
                 ELSE price * 1.05 END;
SELECT plan_name, price FROM membership_plan;
ROLLBACK;

-- ---------------------------------------------------------------------
-- 7. AUTHORIZATION
-- ---------------------------------------------------------------------
DROP ROLE IF EXISTS gym_front_desk;
CREATE ROLE gym_front_desk;
GRANT SELECT ON gym_membership.member_directory  TO gym_front_desk;
GRANT SELECT ON gym_membership.session_occupancy TO gym_front_desk;
GRANT SELECT, INSERT, UPDATE ON gym_membership.booking  TO gym_front_desk;
GRANT SELECT, INSERT, UPDATE ON gym_membership.check_in TO gym_front_desk;

-- ---------------------------------------------------------------------
-- 8. OPTIONAL: LARGE DATA SET FOR THE PERFORMANCE EXPERIMENTS
--    CALL generate_load(20000);   adds 20,000 synthetic members and their
--    memberships, payments, sessions, bookings and check-ins.
--    Run it once on a freshly loaded database; reload this file to undo.
-- ---------------------------------------------------------------------
DELIMITER $$
CREATE PROCEDURE generate_load(IN p_members INT)
BEGIN
  SET SESSION cte_max_recursion_depth = 1000000;

  INSERT INTO member (member_id, full_name, gender, birth_date, phone, email, branch_id, joined_on)
  WITH RECURSIVE n (i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n WHERE i + 1 < p_members)
  SELECT 1001 + i, CONCAT('Member ', LPAD(CRC32(i) % 1000000, 6, '0'), '-', i),
         IF(CRC32(i + 7) % 2, 'F', 'M'),
         DATE_ADD('1970-01-01', INTERVAL CRC32(i + 11) % 13000 DAY),
         CONCAT('2', LPAD(i, 10, '0')), CONCAT('m', i, '@load.example'),
         1 + CRC32(i + 13) % 3, DATE_ADD('2025-01-01', INTERVAL CRC32(i + 17) % 365 DAY)
  FROM n;

  -- first membership starts on the joining day, the second follows directly
  INSERT INTO membership (member_id, plan_id, start_date, end_date, agreed_price)
  SELECT m.member_id, p.plan_id, m.joined_on,
         DATE_ADD(m.joined_on, INTERVAL p.duration_months MONTH), p.price
  FROM member AS m, membership_plan AS p
  WHERE m.member_id > 1000 AND p.plan_id = 1 + CRC32(m.member_id) % 4;

  INSERT INTO membership (member_id, plan_id, start_date, end_date, agreed_price)
  SELECT f.member_id, p.plan_id, f.end_date,
         DATE_ADD(f.end_date, INTERVAL p.duration_months MONTH), p.price
  FROM (SELECT member_id, MAX(end_date) AS end_date FROM membership
        WHERE member_id > 1000 GROUP BY member_id) AS f, membership_plan AS p
  WHERE p.plan_id = 1 + CRC32(f.member_id + 3) % 4 AND f.end_date <= '2026-12-20';

  INSERT INTO payment (membership_id, paid_at, amount, method)
  SELECT membership_id, TIMESTAMP(start_date, SEC_TO_TIME(32400 + CRC32(membership_id) % 36000)),
         agreed_price, ELT(1 + CRC32(membership_id + 5) % 4, 'wechat', 'alipay', 'card', 'cash')
  FROM membership WHERE member_id > 1000;

  -- every qualification gives one session a day for 500 days
  INSERT INTO class_session (trainer_id, type_id, branch_id, start_at, capacity)
  WITH RECURSIVE d (i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM d WHERE i + 1 < 500)
  SELECT q.trainer_id, q.type_id, t.branch_id,
         TIMESTAMP(DATE_ADD('2025-07-01', INTERVAL d.i DAY), MAKETIME(7 + 2 * q.type_id, 30, 0)), 20
  FROM trainer_qualification AS q, trainer AS t, d
  WHERE q.trainer_id = t.trainer_id;

  -- staged first: the booking trigger locks class_session, so the same
  -- statement must not read that table while it inserts
  DROP TEMPORARY TABLE IF EXISTS new_booking;
  CREATE TEMPORARY TABLE new_booking AS
  WITH RECURSIVE k (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM k WHERE i < 12)
  SELECT s.session_id, ms.member_id, DATE_SUB(s.start_at, INTERVAL 1 DAY) AS booked_at,
         ELT(1 + CRC32(s.session_id + k.i) % 8, 'no_show', 'attended', 'attended', 'attended',
             'attended', 'attended', 'attended', 'attended') AS status
  FROM class_session AS s, k, membership AS ms, membership_plan AS p
  WHERE s.capacity = 20 AND s.start_at < '2026-11-13'
    AND ms.member_id = 1001 + (s.session_id * 7919 + k.i * 611) % p_members
    AND ms.plan_id = p.plan_id AND p.includes_classes
    AND ms.start_date <= DATE(s.start_at) AND DATE(s.start_at) < ms.end_date;
  INSERT INTO booking (session_id, member_id, booked_at, status)
  SELECT session_id, member_id, booked_at, status FROM new_booking;
  DROP TEMPORARY TABLE new_booking;

  INSERT INTO check_in (member_id, branch_id, entered_at, left_at)
  WITH RECURSIVE k (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM k WHERE i < 15),
  v (member_id, branch_id, t) AS (
    SELECT ms.member_id, IF(CRC32(ms.membership_id * 100 + k.i) % 5 = 0, 1 + k.i % 3, m.branch_id),
           TIMESTAMP(DATE_ADD(ms.start_date, INTERVAL
               CRC32(ms.membership_id * 31 + k.i) % DATEDIFF(ms.end_date, ms.start_date) DAY),
               SEC_TO_TIME(21600 + CRC32(ms.membership_id * 17 + k.i) % 54000))
    FROM membership AS ms, member AS m, k
    WHERE ms.member_id = m.member_id AND m.member_id > 1000)
  SELECT member_id, branch_id, t, DATE_ADD(t, INTERVAL 30 + CRC32(t) % 90 MINUTE)
  FROM v WHERE t < '2026-12-20';

  ANALYZE TABLE member, membership, payment, class_session, booking, check_in;
END$$
DELIMITER ;

-- End of file
