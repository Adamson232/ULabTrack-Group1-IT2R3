-- ==========================================
-- ULabTrack: INSERT, SELECT, UPDATE & DELETE (DML)
-- GROUP 1 | BSIT - IT2R3 | MySQL 9.0
-- Prerequisite: Run ULABTRACK DDL.sql first
-- Run this whole file in ONE session (uses session variables)
-- ==========================================
USE ulabtrack_db;

-- ==========================================
-- 0. STAFF AUTHENTICATION SETUP (Passcode + Login)
-- ==========================================

-- 0.1 Add PasscodeHash column only if it does not exist yet (safe to re-run)
SET @col_exists = (
    SELECT COUNT(*)
    FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = 'ulabtrack_db'
      AND LOWER(TABLE_NAME) = 'staff'
      AND COLUMN_NAME = 'PasscodeHash'
);
SET @ddl = IF(@col_exists = 0,
    'ALTER TABLE STAFF ADD COLUMN PasscodeHash CHAR(64) NOT NULL DEFAULT ''''',
    'SELECT ''PasscodeHash already exists'' AS info');
PREPARE stmt FROM @ddl;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- 0.2 Set demo passcodes (only for staff without one):
--     Admin (AccessID 1) -> admin<StaffID>, Staff (AccessID 2) -> staff<StaffID>
--     e.g. 2001 = admin2001, 2002 = staff2002. Stored as SHA-256 hash.
--     (Demo only; real systems should hash with bcrypt/argon2 in the app.)
UPDATE STAFF
SET PasscodeHash = SHA2(CONCAT(IF(AccessID = 1, 'admin', 'staff'), StaffID), 256)
WHERE PasscodeHash = '';

-- 0.3 Initial login: Admin 2001 (matches Figma default session)
SET @attempt_id   = 2001;
SET @attempt_pass = 'admin2001';
SET @verified_id  = NULL;

SELECT StaffID INTO @verified_id
FROM STAFF
WHERE StaffID = @attempt_id
  AND PasscodeHash = SHA2(@attempt_pass, 256);

SET @current_staff_id = @verified_id;

SELECT st.StaffID, st.FullName, al.AccessName AS AccessLevel,
       IF(@current_staff_id IS NULL, 'LOGIN FAILED', 'LOGIN OK') AS LoginResult
FROM STAFF st
JOIN ACCESS_LEVEL al ON al.AccessID = st.AccessID
WHERE st.StaffID = @attempt_id;


-- ==========================================
-- 1. INSERT SCENARIOS
-- ==========================================
START TRANSACTION;

-- 1.1 Single record insert + check generated AUTO_INCREMENT ID
INSERT INTO ACCESS_LEVEL (AccessName)
VALUES ('Auditor');
SELECT LAST_INSERT_ID() AS new_access_id;

-- 1.2 Multiple records insert using DEFAULT values (Good / Available)
INSERT INTO ITEM (ItemName, Category) VALUES
    ('BenQ HDMI Multimedia Projector', 'AV Equipment'),
    ('Lenovo ThinkPad E14 (Unit 12)', 'Devices');

-- 1.3 Supertype + Subtype insert (BORROWER -> STUDENT)
INSERT INTO BORROWER (FullName, ContactNumber, Department)
VALUES ('Carlos M. Navarro', '09175551234', 'College of Information Technology and Computing (CITC)');

SET @new_borrower_id = LAST_INSERT_ID();

INSERT INTO STUDENT (BorrowerID, Course, YearLevel, Section)
VALUES (@new_borrower_id, 'BS in Information Technology (BSIT)', '2nd Year', 'IT2R3');

-- 1.4 INSERT ... SET syntax
INSERT INTO STAFF
SET AccessID = 2,
    FullName = 'Micaela D. Flores',
    JobRole = 'Lab Assistant';

-- 1.5 Borrow checkout insert with explicit NULL return fields
--     (processed by the currently logged-in staff)
UPDATE ITEM
SET Status = 'Borrowed'
WHERE ItemID = 4001 AND Status = 'Available';

INSERT INTO `TRANSACTION`
    (BorrowerID, StaffID, BorrowDate, DurationDays, DueDate, TotalFineAmount, FinePaidStatus)
VALUES
    (@new_borrower_id, @current_staff_id, '2026-11-28', 7, DATE_ADD('2026-11-28', INTERVAL 7 DAY), 0.00, 'N/A');

SET @new_tx_id = LAST_INSERT_ID();

INSERT INTO TRANSACTION_LINE_ITEM
    (TransactionID, ItemID, ReturnDate, ReturnCondition, ItemFineAmount)
VALUES
    (@new_tx_id, 4001, NULL, NULL, 0.00);

-- 1.6 INSERT IGNORE (skips duplicate PK with warning instead of error)
INSERT IGNORE INTO ACCESS_LEVEL (AccessID, AccessName)
VALUES (1, 'DuplicateAdmin');
SHOW WARNINGS;

-- 1.7 Upsert (ON DUPLICATE KEY UPDATE)
INSERT INTO ACCESS_LEVEL (AccessID, AccessName)
VALUES (2, 'Library Staff')
ON DUPLICATE KEY UPDATE AccessName = 'Library Staff';

-- Verify inserts before rolling back
SELECT * FROM ACCESS_LEVEL;
SELECT * FROM BORROWER WHERE BorrowerID = @new_borrower_id;
SELECT * FROM `TRANSACTION` WHERE TransactionID = @new_tx_id;
SELECT * FROM ITEM WHERE ItemID = 4001;

-- Constraint error tests (uncomment one at a time to demonstrate):
-- Error 1062 (Duplicate UNIQUE item on same transaction):
-- INSERT INTO TRANSACTION_LINE_ITEM (TransactionID, ItemID) VALUES (3001, 4001);
-- Error 1452 (Invalid Foreign Key):
-- INSERT INTO STAFF (AccessID, FullName, JobRole) VALUES (999, 'Test Staff', 'Clerk');
-- Error 3819 (CHECK constraint violation - DurationDays must be 7):
-- INSERT INTO `TRANSACTION` (BorrowerID, StaffID, BorrowDate, DurationDays, DueDate) VALUES (1001, 2001, '2026-11-28', 5, '2026-12-03');

ROLLBACK;


-- ==========================================
-- 2. SELECT SCENARIOS (Filtering, Aggregates, Joins & Reports)
-- ==========================================

-- 2.1 Selected columns, aliases, ORDER BY, and LIMIT/OFFSET pagination
SELECT ItemID AS ID, ItemName AS Equipment, Category, Status
FROM ITEM
WHERE Status = 'Available'
ORDER BY ItemName ASC
LIMIT 5 OFFSET 0;

-- 2.2 DISTINCT values
SELECT DISTINCT Department
FROM BORROWER
ORDER BY Department;

-- 2.3 Operators: IN, LIKE, BETWEEN, AND/OR, IS NULL
SELECT ItemID, ItemName, Category, Status
FROM ITEM
WHERE Category IN ('AV Equipment', 'Devices')
  AND ItemName LIKE '%Laptop%';

SELECT TransactionID, BorrowerID, BorrowDate, DueDate, TotalFineAmount
FROM `TRANSACTION`
WHERE BorrowDate BETWEEN '2026-10-01' AND '2026-10-07'
ORDER BY BorrowDate, TransactionID;

SELECT LineItemID, TransactionID, ItemID
FROM TRANSACTION_LINE_ITEM
WHERE ReturnDate IS NULL;

-- 2.4 Aggregate functions with GROUP BY and HAVING
SELECT Category, Status, COUNT(*) AS ItemCount
FROM ITEM
GROUP BY Category, Status
ORDER BY Category, Status;

SELECT FinePaidStatus,
       COUNT(*) AS TxCount,
       SUM(TotalFineAmount) AS TotalFines,
       ROUND(AVG(TotalFineAmount), 2) AS AvgFine,
       MAX(TotalFineAmount) AS HighestFine
FROM `TRANSACTION`
GROUP BY FinePaidStatus
HAVING SUM(TotalFineAmount) >= 0;

-- 2.5 Multi-table INNER JOIN: Complete Transaction Receipt
SELECT t.TransactionID,
       b.FullName AS Borrower,
       st.FullName AS ProcessedBy,
       i.ItemName,
       t.BorrowDate,
       t.DueDate,
       IFNULL(CAST(li.ReturnDate AS CHAR), 'Not Returned') AS ReturnDate,
       IFNULL(li.ReturnCondition, 'Still Out') AS ReturnCondition,
       li.ItemFineAmount,
       t.TotalFineAmount,
       t.FinePaidStatus
FROM `TRANSACTION` t
JOIN BORROWER b ON b.BorrowerID = t.BorrowerID
JOIN STAFF st ON st.StaffID = t.StaffID
JOIN TRANSACTION_LINE_ITEM li ON li.TransactionID = t.TransactionID
JOIN ITEM i ON i.ItemID = li.ItemID
ORDER BY t.TransactionID;

-- 2.6 LEFT JOIN: Staff processing performance (includes staff with 0 transactions)
SELECT st.StaffID,
       st.FullName AS StaffName,
       al.AccessName AS AccessLevel,
       COUNT(DISTINCT t.TransactionID) AS TransactionsHandled,
       COALESCE(SUM(t.TotalFineAmount), 0.00) AS TotalFinesRecorded
FROM STAFF st
JOIN ACCESS_LEVEL al ON al.AccessID = st.AccessID
LEFT JOIN `TRANSACTION` t ON t.StaffID = st.StaffID
GROUP BY st.StaffID, st.FullName, al.AccessName
ORDER BY TransactionsHandled DESC, st.StaffID;

-- 2.7 Subquery with NOT EXISTS: Borrowers who have never borrowed
SELECT b.BorrowerID, b.FullName, b.Department
FROM BORROWER b
WHERE NOT EXISTS (
    SELECT 1 FROM `TRANSACTION` t WHERE t.BorrowerID = b.BorrowerID
)
ORDER BY b.BorrowerID;

-- 2.8 CTE + CASE + Window RANK(): Unpaid fines leaderboard
WITH BorrowerFineSummary AS (
    SELECT b.BorrowerID,
           b.FullName,
           CASE
               WHEN MAX(s.BorrowerID) IS NOT NULL THEN 'Student'
               WHEN MAX(tc.BorrowerID) IS NOT NULL THEN 'Teacher'
               ELSE 'Unassigned'
           END AS BorrowerRole,
           COUNT(t.TransactionID) AS UnpaidTransactions,
           SUM(t.TotalFineAmount) AS TotalUnpaidFines
    FROM BORROWER b
    LEFT JOIN STUDENT s ON s.BorrowerID = b.BorrowerID
    LEFT JOIN TEACHER tc ON tc.BorrowerID = b.BorrowerID
    JOIN `TRANSACTION` t ON t.BorrowerID = b.BorrowerID
    WHERE t.FinePaidStatus = 'Unpaid'
    GROUP BY b.BorrowerID, b.FullName
)
SELECT BorrowerID,
       FullName,
       BorrowerRole,
       UnpaidTransactions,
       TotalUnpaidFines,
       RANK() OVER (ORDER BY TotalUnpaidFines DESC) AS FineRank
FROM BorrowerFineSummary
ORDER BY FineRank, BorrowerID;

-- 2.9 Computed overdue items (replaces a stored 'Overdue' status)
--     Reference date matches the Figma dashboard (2026-11-11)
SET @ref_date = '2026-11-11';

SELECT i.ItemID,
       i.ItemName,
       i.Status,
       t.TransactionID,
       t.DueDate,
       DATEDIFF(@ref_date, t.DueDate) AS DaysLate,
       DATEDIFF(@ref_date, t.DueDate) * 25.00 AS LateFeeSoFar
FROM ITEM i
JOIN TRANSACTION_LINE_ITEM li ON li.ItemID = i.ItemID AND li.ReturnDate IS NULL
JOIN `TRANSACTION` t ON t.TransactionID = li.TransactionID
WHERE t.DueDate < @ref_date
ORDER BY t.DueDate, i.ItemID;


-- ==========================================
-- 3. UPDATE SCENARIOS
-- ==========================================
START TRANSACTION;

-- 3.1 Single-column update
UPDATE BORROWER
SET ContactNumber = '09179998888'
WHERE BorrowerID = 1001;

-- 3.2 Multiple-column update
UPDATE ITEM
SET CurrentCondition = 'Damaged',
    Status = 'Damaged'
WHERE ItemID = 4003;

-- 3.3 Update using DEFAULT keyword
UPDATE ITEM
SET Status = DEFAULT
WHERE ItemID = 4006;

-- 3.4 Conditional CASE update across multiple rows
UPDATE ITEM
SET Status = CASE ItemID
    WHEN 4008 THEN 'Available'
    WHEN 4009 THEN 'Borrowed'
    ELSE Status
END
WHERE ItemID IN (4008, 4009);

-- 3.5 Operational Return + Late Fine Calculation with SAVEPOINT
--     Return date matches the Figma modal (11/11/2026 -> 29 days late = PHP 725.00)
SAVEPOINT before_return;

SET @return_date = '2026-11-11';

SELECT DueDate INTO @due_date
FROM `TRANSACTION`
WHERE TransactionID = 3006
FOR UPDATE;

UPDATE TRANSACTION_LINE_ITEM
SET ReturnDate = @return_date,
    ReturnCondition = 'Good',
    ItemFineAmount = 0.00
WHERE LineItemID = 5006;

UPDATE ITEM
SET CurrentCondition = 'Good',
    Status = 'Available'
WHERE ItemID = 4006;

SET @late_fee = GREATEST(DATEDIFF(@return_date, @due_date), 0) * 25.00;

UPDATE `TRANSACTION`
SET TotalFineAmount = @late_fee,
    FinePaidStatus = IF(@late_fee > 0, 'Unpaid', 'N/A')
WHERE TransactionID = 3006;

SELECT TransactionID, DueDate, TotalFineAmount, FinePaidStatus
FROM `TRANSACTION`
WHERE TransactionID = 3006;

ROLLBACK TO SAVEPOINT before_return;

-- 3.6 UPDATE with JOIN: Settle fine & restore borrower eligibility
UPDATE `TRANSACTION` t
JOIN BORROWER b ON b.BorrowerID = t.BorrowerID
SET t.FinePaidStatus = 'Paid',
    b.Eligibility = 1
WHERE t.TransactionID = 3003
  AND t.FinePaidStatus = 'Unpaid';

SELECT b.BorrowerID, b.FullName, b.Eligibility, t.TransactionID, t.TotalFineAmount, t.FinePaidStatus
FROM BORROWER b
JOIN `TRANSACTION` t ON t.BorrowerID = b.BorrowerID
WHERE t.TransactionID = 3003;

ROLLBACK;


-- ==========================================
-- 4. DELETE SCENARIOS
-- ==========================================
START TRANSACTION;

-- 4.1 Single-row delete of an unreferenced record (Staff 2006 has 0 transactions)
DELETE FROM STAFF
WHERE StaffID = 2006;

-- 4.2 Child-before-parent delete (Subtype TEACHER -> Supertype BORROWER)
DELETE FROM TEACHER
WHERE BorrowerID = 1020;

DELETE FROM BORROWER
WHERE BorrowerID = 1020;

-- 4.3 Multiple-row delete of unreferenced teacher records
DELETE FROM TEACHER
WHERE BorrowerID IN (1018, 1019);

DELETE FROM BORROWER
WHERE BorrowerID IN (1018, 1019);

-- 4.4 Child-before-parent delete on a transaction (Line Item -> Transaction Header)
DELETE FROM TRANSACTION_LINE_ITEM
WHERE LineItemID = 5001;

DELETE FROM `TRANSACTION`
WHERE TransactionID = 3001;

-- 4.5 Soft delete / deactivation (Admin only: AccessID = 1)
--     Affects 0 rows if the logged-in staff is not an Admin
UPDATE BORROWER
SET Eligibility = 0
WHERE BorrowerID = 1002
  AND EXISTS (
      SELECT 1 FROM STAFF
      WHERE StaffID = @current_staff_id AND AccessID = 1
  );

SELECT ROW_COUNT() AS suspended_rows;

SELECT BorrowerID, FullName, Eligibility
FROM BORROWER
WHERE Eligibility = 1;

-- Constraint error test (uncomment to demonstrate Error 1451: ON DELETE RESTRICT):
-- DELETE FROM ITEM WHERE ItemID = 4001;

ROLLBACK;


-- ==========================================
-- 5. PERMANENT COMMIT WORKFLOW (Complete Borrow Checkout)
-- Note: Re-run ULABTRACK DDL.sql afterward to restore the 10-row baseline
-- ==========================================
START TRANSACTION;

-- 5.1 Lock item row to prevent double-borrowing.
SELECT ItemID, ItemName, Status
FROM ITEM
WHERE ItemID = 4002
FOR UPDATE;

UPDATE ITEM
SET Status = 'Borrowed'
WHERE ItemID = 4002 AND Status = 'Available';

SELECT ROW_COUNT() AS affected_rows;

-- 5.2 Application rule: if affected_rows = 0, run ROLLBACK and stop.

INSERT INTO `TRANSACTION`
    (BorrowerID, StaffID, BorrowDate, DurationDays, DueDate, TotalFineAmount, FinePaidStatus)
VALUES
    (1011, @current_staff_id, '2026-12-09', 7, DATE_ADD('2026-12-09', INTERVAL 7 DAY), 0.00, 'N/A');

SET @committed_tx_id = LAST_INSERT_ID();

INSERT INTO TRANSACTION_LINE_ITEM
    (TransactionID, ItemID, ReturnDate, ReturnCondition, ItemFineAmount)
VALUES
    (@committed_tx_id, 4002, NULL, NULL, 0.00);

COMMIT;

-- 5.3 Verify the permanently committed checkout
SELECT t.TransactionID,
       b.FullName AS Borrower,
       st.FullName AS ProcessedBy,
       i.ItemName,
       i.Status,
       t.BorrowDate,
       t.DueDate
FROM `TRANSACTION` t
JOIN BORROWER b ON b.BorrowerID = t.BorrowerID
JOIN STAFF st ON st.StaffID = t.StaffID
JOIN TRANSACTION_LINE_ITEM li ON li.TransactionID = t.TransactionID
JOIN ITEM i ON i.ItemID = li.ItemID
WHERE t.TransactionID = @committed_tx_id;

-- 5.4 Final Database Verification
-- 5.4.1 Check the current status of the borrowed item.
SELECT ItemID,
       ItemName,
       Status,
       CurrentCondition
FROM ITEM
WHERE ItemID = 4002;

-- 5.4.2 Check the transaction count and total fines recorded.
SELECT COUNT(*) AS TotalTransactions,
       COALESCE(SUM(TotalFineAmount), 0.00) AS TotalFinesRecorded
FROM `TRANSACTION`;

-- 5.4.3 Verify that the newly created transaction has exactly one line item.
SELECT t.TransactionID,
       COUNT(li.LineItemID) AS TotalItemsBorrowed
FROM `TRANSACTION` t
LEFT JOIN TRANSACTION_LINE_ITEM li
    ON li.TransactionID = t.TransactionID
WHERE t.TransactionID = @committed_tx_id
GROUP BY t.TransactionID;

-- 5.4.4 Confirm that the checkout was permanently saved.
SELECT
    CASE
        WHEN EXISTS (
            SELECT 1
            FROM `TRANSACTION`
            WHERE TransactionID = @committed_tx_id
        )
        AND EXISTS (
            SELECT 1
            FROM ITEM
            WHERE ItemID = 4002
              AND Status = 'Borrowed'
        )
        THEN 'CHECKOUT SUCCESSFULLY COMMITTED'
        ELSE 'CHECKOUT VERIFICATION FAILED'
    END AS CheckoutResult;


-- ==========================================
-- 6. SWITCH STAFF WITH PASSCODE (Re-authentication demo)
-- ==========================================

-- 6.1 Failed switch: correct Staff ID, WRONG passcode -> session stays on current staff
SET @attempt_id   = 2002;
SET @attempt_pass = 'wrongpass';
SET @verified_id  = NULL;

SELECT StaffID INTO @verified_id
FROM STAFF
WHERE StaffID = @attempt_id
  AND PasscodeHash = SHA2(@attempt_pass, 256);

SET @current_staff_id = COALESCE(@verified_id, @current_staff_id);

SELECT @attempt_id AS AttemptedStaffID,
       IF(@verified_id IS NULL, 'SWITCH REJECTED: Invalid Staff ID or passcode', 'SWITCH OK') AS SwitchResult,
       @current_staff_id AS ActiveStaffID;

-- 6.2 Successful switch: Staff 2002 with the CORRECT passcode
SET @attempt_id   = 2002;
SET @attempt_pass = 'staff2002';
SET @verified_id  = NULL;

SELECT StaffID INTO @verified_id
FROM STAFF
WHERE StaffID = @attempt_id
  AND PasscodeHash = SHA2(@attempt_pass, 256);

SET @current_staff_id = COALESCE(@verified_id, @current_staff_id);

SELECT st.StaffID, st.FullName, al.AccessName AS AccessLevel,
       IF(@verified_id IS NULL, 'SWITCH REJECTED', 'SWITCH OK') AS SwitchResult
FROM STAFF st
JOIN ACCESS_LEVEL al ON al.AccessID = st.AccessID
WHERE st.StaffID = @current_staff_id;

-- 6.3 Access level enforcement: Staff (Level 2) cannot suspend a borrower
START TRANSACTION;

UPDATE BORROWER
SET Eligibility = 0
WHERE BorrowerID = 1002
  AND EXISTS (
      SELECT 1 FROM STAFF
      WHERE StaffID = @current_staff_id AND AccessID = 1
  );

SELECT ROW_COUNT() AS suspended_rows;   -- 0 = blocked because Staff is not Admin

ROLLBACK;
