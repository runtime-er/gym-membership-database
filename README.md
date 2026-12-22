# Gym Membership Database

Course project for Database Systems at Nanjing University of Information Science & Technology (NUIST).

A MySQL database for a fictional gym with three branches in Nanjing. It covers members, membership plans, payments, trainers, classes, bookings and visits. All people in the data are invented.

## Schema

The database has 11 tables linked by 13 foreign keys.

![Schema diagram](schema_diagram.png)

## Files

| File | Content |
| --- | --- |
| `gym_membership.sql` | Tables, constraints, triggers, procedures, views, sample data and queries |
| `schema_diagram.png` | Schema diagram of the whole database |

## How to run

You need MySQL 8.0.16 or later.

**Warning:** the script deletes any existing database called `gym_membership` and creates it again.

In MySQL Workbench, open `gym_membership.sql` and run the whole script. From a terminal, use:

```
mysql -u root -p < gym_membership.sql
```

To add the large data set used in the performance tests (20,000 members and about 558,000 visits), run this once:

```sql
CALL gym_membership.generate_load(20000);
```

## Business rules enforced by the database

- A trainer can only teach class types they are qualified for (composite foreign key).
- A class cannot be overbooked, even when many people book at once (trigger with a row lock).
- Booking a class needs an active membership that includes classes (trigger).
- A member cannot hold two overlapping memberships (trigger).
- A sale stores the membership and its payment together, or neither (transaction).

## Author

Nemakonde Vals Tichaona ([runtime-er](https://github.com/runtime-er))
